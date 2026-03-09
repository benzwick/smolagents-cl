;;;; test-utils.lisp --- Tests for the utils module
;;;;
;;;; Tests correspond to Python's tests/test_utils.py.
;;;; Uses FiveAM testing framework.

(in-package #:smolagents-tests)

(def-suite utils-tests
  :description "Tests for smolagents/utils module"
  :in smolagents-tests)

(in-suite utils-tests)

;;;; ============================================================
;;;; Error Hierarchy Tests
;;;; ============================================================

(test agent-error-creation
  "Test that agent errors can be created and have correct messages."
  (handler-case
      (error 'smolagents/utils:agent-error :message "test error")
    (smolagents/utils:agent-error (e)
      (is (string= "test error" (smolagents/utils:agent-error-message e))))))

(test agent-error-hierarchy
  "Test that agent error hierarchy is correct."
  ;; agent-parsing-error is a subtype of agent-error
  (handler-case
      (error 'smolagents/utils:agent-parsing-error :message "parse error")
    (smolagents/utils:agent-error (e)
      (is (typep e 'smolagents/utils:agent-parsing-error))
      (is (string= "parse error" (smolagents/utils:agent-error-message e)))))
  ;; agent-tool-call-error is a subtype of agent-execution-error
  (handler-case
      (error 'smolagents/utils:agent-tool-call-error :message "tool call error")
    (smolagents/utils:agent-execution-error (e)
      (is (typep e 'smolagents/utils:agent-tool-call-error)))))

(test agent-error-to-alist
  "Test that agent errors can be serialized to alists."
  (handler-case
      (error 'smolagents/utils:agent-parsing-error :message "bad parse")
    (smolagents/utils:agent-error (e)
      (let ((alist (smolagents/utils:error-to-alist e)))
        (is (string= "bad parse" (cdr (assoc :message alist))))
        (is (stringp (cdr (assoc :type alist))))))))

;;;; ============================================================
;;;; Sanitize Tests
;;;; ============================================================

(test sanitize-for-rich-nil
  "Test sanitize-for-rich with NIL input."
  (is (string= "" (smolagents/utils:sanitize-for-rich nil))))

(test sanitize-for-rich-string
  "Test sanitize-for-rich with normal string input."
  (is (string= "hello world" (smolagents/utils:sanitize-for-rich "hello world"))))

(test sanitize-for-rich-preserves-whitespace
  "Test that sanitize-for-rich preserves newlines, tabs, returns."
  (let ((result (smolagents/utils:sanitize-for-rich (format nil "line1~%line2~Ttab"))))
    (is (search (string #\Newline) result))))

(test sanitize-for-rich-replaces-control-chars
  "Test that control characters are replaced with escape sequences."
  (let ((result (smolagents/utils:sanitize-for-rich (format nil "~C" (code-char 0)))))
    (is (string= "\\x00" result))))

;;;; ============================================================
;;;; JSON Utility Tests
;;;; ============================================================

(test make-json-serializable-primitives
  "Test make-json-serializable with primitive types."
  (is (eq :null (smolagents/utils:make-json-serializable nil)))
  (is (eq t (smolagents/utils:make-json-serializable t)))
  (is (string= "hello" (smolagents/utils:make-json-serializable "hello")))
  (is (= 42 (smolagents/utils:make-json-serializable 42)))
  (is (= 3.14 (smolagents/utils:make-json-serializable 3.14))))

(test make-json-serializable-lists
  "Test make-json-serializable with lists."
  (let ((result (smolagents/utils:make-json-serializable '(1 2 3))))
    (is (equal '(1 2 3) result))))

(test parse-json-blob-simple
  "Test parse-json-blob with a simple JSON object."
  (multiple-value-bind (data prefix)
      (smolagents/utils:parse-json-blob "Here is the JSON: {\"key\": \"value\"}")
    (is (string= "value" (cdr (assoc :key data))))
    (is (string= "Here is the JSON: " prefix))))

(test parse-json-blob-no-json
  "Test parse-json-blob with no JSON - should signal error."
  (signals error
    (smolagents/utils:parse-json-blob "no json here")))

;;;; ============================================================
;;;; Code Extraction Tests
;;;; ============================================================

(test extract-code-from-text-basic
  "Test extract-code-from-text with basic code block."
  (let ((result (smolagents/utils:extract-code-from-text
                 "Some text ```python
print('hello')
``` more text"
                 "```python" "```")))
    (is (not (null result)))
    (is (search "print" result))))

(test extract-code-from-text-no-match
  "Test extract-code-from-text returns NIL when no match."
  (is (null (smolagents/utils:extract-code-from-text "no code here" "```python" "```"))))

(test parse-code-blobs-error
  "Test parse-code-blobs signals error when no code block found."
  (signals error
    (smolagents/utils:parse-code-blobs "just some text" "<code>" "</code>")))

;;;; ============================================================
;;;; Content Truncation Tests
;;;; ============================================================

(test truncate-content-short
  "Test truncate-content with short content (no truncation)."
  (is (string= "short" (smolagents/utils:truncate-content "short" 100))))

(test truncate-content-long
  "Test truncate-content with content exceeding max length."
  (let* ((long-string (make-string 100 :initial-element #\a))
         (result (smolagents/utils:truncate-content long-string 50)))
    (is (search "truncated" result))
    ;; Result should contain beginning and end of original
    (is (search "aaaa" result))))

;;;; ============================================================
;;;; Name Validation Tests
;;;; ============================================================

(test is-valid-name-valid
  "Test is-valid-name with valid names."
  (is (smolagents/utils:is-valid-name "my_tool"))
  (is (smolagents/utils:is-valid-name "search"))
  (is (smolagents/utils:is-valid-name "_private"))
  (is (smolagents/utils:is-valid-name "my-tool")))

(test is-valid-name-invalid
  "Test is-valid-name with invalid names."
  (is (not (smolagents/utils:is-valid-name "")))
  (is (not (smolagents/utils:is-valid-name "123abc")))
  (is (not (smolagents/utils:is-valid-name nil))))

;;;; ============================================================
;;;; Rate Limiter Tests
;;;; ============================================================

(test rate-limiter-disabled
  "Test rate limiter when disabled (nil requests-per-minute)."
  (let ((rl (smolagents/utils:make-rate-limiter)))
    (is (not (smolagents/utils:rate-limiter-enabled rl)))
    ;; Throttle should be a no-op
    (smolagents/utils:throttle rl)))

(test rate-limiter-enabled
  "Test rate limiter creation with a rate."
  (let ((rl (smolagents/utils:make-rate-limiter 60.0)))
    (is (smolagents/utils:rate-limiter-enabled rl))
    (is (= 1.0 (smolagents/utils:rate-limiter-interval rl)))))

;;;; ============================================================
;;;; Retrying Tests
;;;; ============================================================

(test retrying-no-retry
  "Test retrying with max-attempts=1 (no retry)."
  (let ((r (smolagents/utils:make-retrying :max-attempts 1))
        (call-count 0))
    (is (= 42 (smolagents/utils:call-with-retry r
                (lambda () (incf call-count) 42))))
    (is (= 1 call-count))))

(test retrying-success-after-retry
  "Test retrying succeeds after initial failure."
  (let ((r (smolagents/utils:make-retrying
            :max-attempts 3
            :wait-seconds 0.01
            :retry-predicate (lambda (e) (declare (ignore e)) t)))
        (call-count 0))
    (is (= 42 (smolagents/utils:call-with-retry r
                (lambda ()
                  (incf call-count)
                  (when (< call-count 2)
                    (error "transient error"))
                  42))))
    (is (= 2 call-count))))

(test retrying-all-attempts-fail
  "Test retrying signals error after exhausting all attempts."
  (let ((r (smolagents/utils:make-retrying
            :max-attempts 2
            :wait-seconds 0.01
            :retry-predicate (lambda (e) (declare (ignore e)) t))))
    (signals error
      (smolagents/utils:call-with-retry r
        (lambda () (error "always fails"))))))
