;;;; utils.lisp --- Utility functions and error types for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/utils.py.
;;;; It provides:
;;;;   - Agent error hierarchy (AgentError, AgentParsingError, etc.)
;;;;   - JSON parsing utilities
;;;;   - Code extraction from LLM output
;;;;   - Content truncation
;;;;   - Rate limiting
;;;;   - Retry logic with exponential backoff
;;;;
;;;; Key differences from Python:
;;;;   - Uses CL condition system instead of Python exceptions
;;;;   - Uses log4cl instead of Python's logging module
;;;;   - sanitize-for-rich is simplified since we don't use Rich library
;;;;   - Rate limiter uses bordeaux-threads for sleeping

(in-package #:smolagents/utils)

(log:config :info)

;;;; ============================================================
;;;; Error/Condition Hierarchy
;;;; ============================================================
;;;; Maps to Python's AgentError hierarchy.
;;;; We use CL conditions which are more powerful than Python exceptions.
;;;; The hierarchy is:
;;;;   agent-error
;;;;     agent-parsing-error
;;;;     agent-execution-error
;;;;       agent-tool-call-error
;;;;       agent-tool-execution-error
;;;;     agent-max-steps-error
;;;;     agent-generation-error

(define-condition agent-error (error)
  ((message :initarg :message
            :reader agent-error-message
            :type string
            :documentation "Human-readable error message describing what went wrong."))
  (:documentation "Base condition for all agent-related errors.
Corresponds to Python's AgentError class.")
  (:report (lambda (condition stream)
             (format stream "Agent error: ~A" (agent-error-message condition)))))

(define-condition agent-parsing-error (agent-error)
  ()
  (:documentation "Condition raised when the agent fails to parse LLM output.
For example, when the LLM output doesn't contain a valid code block
or JSON blob. Corresponds to Python's AgentParsingError."))

(define-condition agent-execution-error (agent-error)
  ()
  (:documentation "Condition raised when code execution fails within the agent.
Corresponds to Python's AgentExecutionError."))

(define-condition agent-max-steps-error (agent-error)
  ()
  (:documentation "Condition raised when the agent exceeds the maximum number of steps.
This is a safety mechanism to prevent infinite loops.
Corresponds to Python's AgentMaxStepsError."))

(define-condition agent-tool-call-error (agent-execution-error)
  ()
  (:documentation "Condition raised when a tool is called with incorrect arguments.
Corresponds to Python's AgentToolCallError."))

(define-condition agent-tool-execution-error (agent-execution-error)
  ()
  (:documentation "Condition raised when a tool execution fails.
Corresponds to Python's AgentToolExecutionError."))

(define-condition agent-generation-error (agent-error)
  ()
  (:documentation "Condition raised when the LLM fails to generate a response.
For example, API errors, rate limits, or malformed responses.
Corresponds to Python's AgentGenerationError."))

;;;; ============================================================
;;;; Error helper - creates and logs an error
;;;; ============================================================

(defun make-agent-error (condition-type message &optional (logger-fn #'log:error))
  "Create and signal an agent error condition, logging it first.
This mirrors the Python AgentError.__init__ which logs the error via the AgentLogger.

CONDITION-TYPE - the condition class to signal (e.g., 'agent-parsing-error)
MESSAGE - human-readable error message
LOGGER-FN - logging function to call before signaling (default: log:error)"
  (funcall logger-fn "~A: ~A" condition-type message)
  (error condition-type :message message))

;;;; ============================================================
;;;; Error to-alist (for serialization, maps to Python's dict())
;;;; ============================================================

(defgeneric error-to-alist (error)
  (:documentation "Convert an agent error to an association list for serialization.
Corresponds to Python's AgentError.dict() method."))

(defmethod error-to-alist ((err agent-error))
  `((:type . ,(symbol-name (type-of err)))
    (:message . ,(agent-error-message err))))

;;;; ============================================================
;;;; Constants
;;;; ============================================================

(defparameter +base-builtin-modules+
  '("collections" "datetime" "itertools" "math" "queue"
    "random" "re" "stat" "statistics" "time" "unicodedata")
  "List of Python built-in modules that are safe to allow in sandboxed execution.
These correspond to the BASE_BUILTIN_MODULES list in Python.
In the CL port, these serve as documentation of what the Python version allows;
the CL executor will have its own set of safe packages.")

(defparameter +max-length-truncate-content+ 20000
  "Maximum character length for content before truncation.
Corresponds to Python's MAX_LENGTH_TRUNCATE_CONTENT constant.")

;;;; ============================================================
;;;; Sanitize for display (simplified - no Rich library in CL)
;;;; ============================================================

(defun sanitize-for-rich (value)
  "Convert arbitrary values into a safe string for display.
This is a simplified version of Python's sanitize_for_rich() since we don't
use the Rich library in CL. It handles:
  - NIL -> empty string
  - Strings -> control character replacement
  - Other values -> string conversion via FORMAT

Control characters (except newline, tab, return) are replaced with
visible escape sequences like \\x00 for debugging clarity."
  (let ((s (cond
             ((null value) "")
             ((stringp value) value)
             (t (format nil "~A" value)))))
    ;; Replace control characters except common whitespace
    (with-output-to-string (out)
      (loop for ch across s
            for code = (char-code ch)
            do (cond
                 ((member ch '(#\Newline #\Tab #\Return))
                  (write-char ch out))
                 ((or (< code 32) (= code 127))
                  (format out "\\x~2,'0x" code))
                 (t
                  (write-char ch out)))))))

;;;; ============================================================
;;;; JSON Utilities
;;;; ============================================================

(defun make-json-serializable (obj)
  "Recursively make an object JSON-serializable by converting it to
basic CL types (strings, numbers, lists, alists).
Corresponds to Python's make_json_serializable().

OBJ can be:
  - NIL (null)
  - A string, number, or boolean (returned as-is)
  - A list (each element is recursively converted)
  - An alist (keys stringified, values recursively converted)
  - Any other object (converted to string via FORMAT)"
  (cond
    ((null obj) :null)
    ((eq obj t) t)
    ((or (stringp obj) (numberp obj)) obj)
    ;; Check if it's an alist (list of cons cells with non-numeric keys)
    ((and (listp obj)
          (every (lambda (x) (and (consp x) (or (stringp (car x)) (symbolp (car x))))) obj))
     (mapcar (lambda (pair)
               (cons (if (symbolp (car pair))
                         (string-downcase (symbol-name (car pair)))
                         (car pair))
                     (make-json-serializable (cdr pair))))
             obj))
    ;; Regular list -> convert each element
    ((listp obj)
     (mapcar #'make-json-serializable obj))
    ;; Fallback: convert to string
    (t (format nil "~A" obj))))

(defun parse-json-blob (json-blob)
  "Extract a JSON object from a string that may contain other text.
Returns two values: the parsed JSON data (as an alist) and the text
before the JSON blob.

Corresponds to Python's parse_json_blob(). Searches for the first '{' and
last '}' to extract the JSON substring, then parses it.

Signals an error if:
  - No JSON blob is found (no curly braces)
  - The JSON is malformed"
  (log:debug "Parsing JSON blob from text of length ~D" (length json-blob))
  (let* ((first-brace (position #\{ json-blob))
         (last-brace (position #\} json-blob :from-end t)))
    (unless (and first-brace last-brace)
      (log:error "No JSON blob found in text: ~A" (truncate-content json-blob 200))
      (error "The model output does not contain any JSON blob."))
    (let ((json-str (subseq json-blob first-brace (1+ last-brace))))
      (handler-case
          (let ((parsed (cl-json:decode-json-from-string json-str)))
            (log:debug "Successfully parsed JSON blob")
            (values parsed (subseq json-blob 0 first-brace)))
        (error (e)
          (log:error "Failed to parse JSON blob: ~A" e)
          (error "The JSON blob is invalid: ~A.~%JSON blob was: ~A" e json-str))))))

;;;; ============================================================
;;;; Code Extraction
;;;; ============================================================

(defun extract-code-from-text (text open-tag close-tag)
  "Extract code blocks from text delimited by OPEN-TAG and CLOSE-TAG.
Returns the extracted code as a string, or NIL if no matches found.
Multiple code blocks are joined with double newlines.

Corresponds to Python's extract_code_from_text().

OPEN-TAG and CLOSE-TAG are regex patterns (as strings) for the delimiters.
For example: (extract-code-from-text text \"```python\" \"```\")"
  (log:debug "Extracting code from text with tags: ~A ... ~A" open-tag close-tag)
  (let* ((pattern (format nil "~A(.*?)~A" open-tag close-tag))
         (matches '()))
    ;; Use cl-ppcre for regex matching with DOTALL mode
    (cl-ppcre:do-register-groups (code)
        (pattern text)
      (let ((trimmed (string-trim '(#\Space #\Newline #\Tab) code)))
        (when (plusp (length trimmed))
          (push trimmed matches))))
    (when matches
      (let ((result (format nil "~{~A~^~%~%~}" (nreverse matches))))
        (log:debug "Extracted ~D code block(s)" (length matches))
        result))))

(defun parse-code-blobs (text open-tag close-tag)
  "Extract code blocks from LLM output text.
Tries the specified tags first, then falls back to markdown code fences.

Corresponds to Python's parse_code_blobs().

Signals a VALUE-ERROR if no valid code block is found."
  (log:debug "Parsing code blobs from text of length ~D" (length text))
  ;; Try specified tags first
  (let ((matches (extract-code-from-text text open-tag close-tag)))
    (when matches
      (log:debug "Found code block with specified tags")
      (return-from parse-code-blobs matches)))
  ;; Fallback to markdown pattern
  (let ((matches (extract-code-from-text text "```(?:python|py|lisp|cl)" "```")))
    (when matches
      (log:debug "Found code block with markdown fence fallback")
      (return-from parse-code-blobs matches)))
  ;; No code block found - signal error with helpful message
  (log:error "No code block found in text: ~A" (truncate-content text 500))
  (if (and (search "final" text) (search "answer" text))
      (error "Your code snippet is invalid, because the regex pattern ~A(.*?)~A was not found.~%~
              It seems like you're trying to return the final answer. Use:~%~
              ~A~%final_answer(\"YOUR FINAL ANSWER HERE\")~%~A"
             open-tag close-tag open-tag close-tag)
      (error "Your code snippet is invalid, because the regex pattern ~A(.*?)~A was not found.~%~
              Here is your snippet: ~A~%~
              Make sure to include code with the correct pattern."
             open-tag close-tag text)))

;;;; ============================================================
;;;; Content Truncation
;;;; ============================================================

(defun truncate-content (content &optional (max-length +max-length-truncate-content+))
  "Truncate CONTENT to MAX-LENGTH characters, preserving the beginning and end.
If the content is shorter than MAX-LENGTH, it is returned unchanged.
Otherwise, the middle is replaced with a truncation notice.

Corresponds to Python's truncate_content()."
  (if (<= (length content) max-length)
      content
      (let ((half (floor max-length 2)))
        (log:debug "Truncating content from ~D to ~D characters" (length content) max-length)
        (format nil "~A~%..._This content has been truncated to stay below ~D characters_...~%~A"
                (subseq content 0 half)
                max-length
                (subseq content (- (length content) half))))))

;;;; ============================================================
;;;; Name Validation
;;;; ============================================================

(defun is-valid-name (name)
  "Check if NAME is a valid identifier.
In CL context, this checks if the string is a valid symbol name
(non-empty, no spaces, doesn't start with a number).

Corresponds to Python's is_valid_name() which checks against Python's
identifier rules and keyword list."
  (and (stringp name)
       (plusp (length name))
       ;; Must start with a letter or underscore
       (or (alpha-char-p (char name 0))
           (char= (char name 0) #\_))
       ;; Must contain only alphanumeric, underscore, or hyphen
       (every (lambda (ch)
                (or (alphanumericp ch)
                    (char= ch #\_)
                    (char= ch #\-)))
              name)))

;;;; ============================================================
;;;; Rate Limiter
;;;; ============================================================
;;;; Corresponds to Python's RateLimiter class.

(defstruct (rate-limiter
            (:constructor make-rate-limiter
                (&optional requests-per-minute
                 &aux
                   (enabled (not (null requests-per-minute)))
                   (interval (if requests-per-minute
                                 (/ 60.0 requests-per-minute)
                                 0.0))
                   (last-call 0.0))))
  "Simple rate limiter that enforces a minimum delay between consecutive requests.
Corresponds to Python's RateLimiter class.

REQUESTS-PER-MINUTE - maximum allowed requests per minute (NIL to disable)"
  (enabled nil :type boolean :read-only t)
  (interval 0.0 :type float :read-only t)
  (last-call 0.0 :type float))

(defun throttle (limiter)
  "Pause execution to respect the rate limit, if enabled.
Corresponds to Python's RateLimiter.throttle()."
  (when (rate-limiter-enabled limiter)
    (let* ((now (get-internal-real-time))
           ;; Convert internal time to seconds for comparison
           (now-seconds (/ now internal-time-units-per-second))
           (elapsed (- now-seconds (rate-limiter-last-call limiter))))
      (when (< elapsed (rate-limiter-interval limiter))
        (let ((sleep-time (- (rate-limiter-interval limiter) elapsed)))
          (log:debug "Rate limiter: sleeping ~,3F seconds" sleep-time)
          (sleep sleep-time)))
      (setf (rate-limiter-last-call limiter)
            (/ (get-internal-real-time) internal-time-units-per-second)))))

;;;; ============================================================
;;;; Retry Logic
;;;; ============================================================
;;;; Corresponds to Python's Retrying class.

(defstruct (retrying
            (:constructor make-retrying
                (&key
                   (max-attempts 1)
                   (wait-seconds 0.0)
                   (exponential-base 2.0)
                   (jitter t)
                   retry-predicate
                   (reraise nil))))
  "Retry controller with exponential backoff and jitter.
Inspired by Python's tenacity library, corresponds to Python's Retrying class.

MAX-ATTEMPTS - maximum number of attempts (default 1 = no retry)
WAIT-SECONDS - initial wait time between retries in seconds
EXPONENTIAL-BASE - multiplier for exponential backoff (default 2.0)
JITTER - if T, add random jitter to backoff delay (default T)
RETRY-PREDICATE - function of one arg (condition) returning T to retry
RERAISE - if T, re-raise the original condition (currently always re-raises)"
  (max-attempts 1 :type integer)
  (wait-seconds 0.0 :type float)
  (exponential-base 2.0 :type float)
  (jitter t :type boolean)
  (retry-predicate nil :type (or null function))
  (reraise nil :type boolean))

(defun call-with-retry (retrying fn &rest args)
  "Call FN with ARGS, retrying according to RETRYING configuration.
Uses exponential backoff with optional jitter between retries.

Corresponds to Python's Retrying.__call__().

Returns the result of FN on success.
Signals the last condition on failure after all retries exhausted."
  (let ((delay (retrying-wait-seconds retrying)))
    (loop for attempt from 1 to (retrying-max-attempts retrying)
          do (handler-case
                 (progn
                   (when (> attempt 1)
                     (log:debug "Retry attempt ~D/~D" attempt (retrying-max-attempts retrying)))
                   (return-from call-with-retry (apply fn args)))
               (error (e)
                 (let ((should-retry
                         (and (retrying-retry-predicate retrying)
                              (funcall (retrying-retry-predicate retrying) e))))
                   ;; If this is the last attempt or we shouldn't retry, re-raise
                   (when (or (not should-retry)
                             (>= attempt (retrying-max-attempts retrying)))
                     (log:error "All ~D retry attempts exhausted, signaling: ~A"
                                (retrying-max-attempts retrying) e)
                     (error e))
                   ;; Exponential backoff with jitter
                   (setf delay (* delay
                                  (retrying-exponential-base retrying)
                                  (if (retrying-jitter retrying)
                                      (+ 1.0 (random 1.0))
                                      1.0)))
                   (log:info "Retrying in ~,2F seconds after ~A: ~A"
                             delay (type-of e) e)
                   (when (> delay 0)
                     (sleep delay))))))))
