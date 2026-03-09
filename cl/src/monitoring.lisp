;;;; monitoring.lisp --- Monitoring, logging, and telemetry for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/monitoring.py.
;;;; It provides:
;;;;   - TokenUsage: tracks input/output token counts per step
;;;;   - Timing: tracks start/end time and duration per step
;;;;   - LogLevel: integer log levels (OFF, ERROR, INFO, DEBUG)
;;;;   - AgentLogger: structured logging with formatting
;;;;   - Monitor: aggregates token usage and timing across steps
;;;;
;;;; Key differences from Python:
;;;;   - No Rich library dependency (Rich is a Python terminal formatting library)
;;;;   - Instead, we use log4cl for logging and simple text formatting
;;;;   - AgentLogger wraps log4cl with level-based filtering
;;;;   - The Monitor still tracks the same metrics as Python

(in-package #:smolagents/monitoring)

;;;; ============================================================
;;;; Token Usage
;;;; ============================================================
;;;; Corresponds to Python's TokenUsage dataclass.
;;;; Tracks how many tokens were used for input and output in an LLM call.

(defstruct (token-usage
            (:constructor %make-token-usage))
  "Contains the token usage information for a given step or run.
Corresponds to Python's TokenUsage dataclass.

INPUT-TOKENS - number of tokens in the prompt/input
OUTPUT-TOKENS - number of tokens in the response/output
TOTAL-TOKENS - sum of input and output tokens (auto-computed)"
  (input-tokens 0 :type integer)
  (output-tokens 0 :type integer)
  (total-tokens 0 :type integer))

(defun make-token-usage (&key (input-tokens 0) (output-tokens 0))
  "Create a TokenUsage instance with auto-computed total.
Corresponds to Python's TokenUsage.__post_init__() which computes total_tokens."
  (log:debug "Creating token-usage: input=~D output=~D total=~D"
             input-tokens output-tokens (+ input-tokens output-tokens))
  (%make-token-usage :input-tokens input-tokens
                     :output-tokens output-tokens
                     :total-tokens (+ input-tokens output-tokens)))

(defun token-usage-to-alist (usage)
  "Convert a token-usage to an alist for serialization.
Corresponds to Python's TokenUsage.dict()."
  `((:input-tokens . ,(token-usage-input-tokens usage))
    (:output-tokens . ,(token-usage-output-tokens usage))
    (:total-tokens . ,(token-usage-total-tokens usage))))

;;;; ============================================================
;;;; Timing
;;;; ============================================================
;;;; Corresponds to Python's Timing dataclass.
;;;; Tracks wall-clock start/end times and computes duration.

(defstruct (timing
            (:constructor make-timing (&key start-time end-time)))
  "Contains timing information for a given step or run.
Corresponds to Python's Timing dataclass.

START-TIME - wall-clock time when the step started (seconds, from get-internal-real-time)
END-TIME - wall-clock time when the step ended (NIL if still running)"
  (start-time 0.0 :type real)
  (end-time nil :type (or null real)))

(defun timing-duration (timing)
  "Compute the duration in seconds, or NIL if end-time is not set.
Corresponds to Python's Timing.duration property."
  (when (timing-end-time timing)
    (- (timing-end-time timing) (timing-start-time timing))))

(defun timing-to-alist (timing)
  "Convert a timing to an alist for serialization.
Corresponds to Python's Timing.dict()."
  `((:start-time . ,(timing-start-time timing))
    (:end-time . ,(timing-end-time timing))
    (:duration . ,(timing-duration timing))))

(defun get-current-time ()
  "Get current wall-clock time as a float in seconds.
Used to create Timing instances. This wraps get-internal-real-time
for a consistent interface."
  (float (/ (get-internal-real-time) internal-time-units-per-second)))

;;;; ============================================================
;;;; Log Levels
;;;; ============================================================
;;;; Corresponds to Python's LogLevel IntEnum.

(defconstant +log-level-off+ -1
  "No output. Corresponds to Python's LogLevel.OFF.")
(defconstant +log-level-error+ 0
  "Only errors. Corresponds to Python's LogLevel.ERROR.")
(defconstant +log-level-info+ 1
  "Normal output (default). Corresponds to Python's LogLevel.INFO.")
(defconstant +log-level-debug+ 2
  "Detailed output. Corresponds to Python's LogLevel.DEBUG.")

;;;; ============================================================
;;;; Agent Logger
;;;; ============================================================
;;;; Corresponds to Python's AgentLogger class.
;;;; In Python, this wraps Rich Console for pretty printing.
;;;; In CL, we use log4cl and format strings for output.

(defstruct (agent-logger
            (:constructor make-agent-logger (&key (level +log-level-info+)
                                                  (stream *standard-output*))))
  "Logger for agent operations with level-based filtering.
Corresponds to Python's AgentLogger class.

In Python, this wraps Rich Console for terminal formatting.
In CL, we output to a stream with simple text formatting.

LEVEL - minimum log level to display (default: +log-level-info+)
STREAM - output stream (default: *standard-output*)"
  (level +log-level-info+ :type integer)
  (stream *standard-output* :type stream))

(defun log-message (logger level format-string &rest args)
  "Log a message at the given LEVEL through the agent LOGGER.
Messages below the logger's level are suppressed.
Corresponds to Python's AgentLogger.log().

LOGGER - the agent-logger instance
LEVEL - integer log level (+log-level-error+, +log-level-info+, +log-level-debug+)
FORMAT-STRING - format control string
ARGS - format arguments"
  (when (<= level (agent-logger-level logger))
    (let ((message (apply #'format nil format-string args)))
      (format (agent-logger-stream logger) "~A~%" message)
      (force-output (agent-logger-stream logger))
      ;; Also log via log4cl for structured logging / debugging
      (cond
        ((<= level +log-level-error+)
         (log:error "~A" message))
        ((<= level +log-level-info+)
         (log:info "~A" message))
        (t
         (log:debug "~A" message))))))

(defun log-error (logger message)
  "Log an error message. Corresponds to Python's AgentLogger.log_error()."
  (log-message logger +log-level-error+ "[ERROR] ~A"
               (smolagents/utils:sanitize-for-rich message)))

(defun log-info (logger format-string &rest args)
  "Log an info message."
  (apply #'log-message logger +log-level-info+ format-string args))

(defun log-debug (logger format-string &rest args)
  "Log a debug message."
  (apply #'log-message logger +log-level-debug+ format-string args))

(defun log-rule (logger title &key (level +log-level-info+))
  "Log a horizontal rule with a title.
Corresponds to Python's AgentLogger.log_rule()."
  (log-message logger level "━━━━━━━━━━━━━━━━ ~A ━━━━━━━━━━━━━━━━" title))

(defun log-code (logger title content &key (level +log-level-info+))
  "Log a code block with a title.
Corresponds to Python's AgentLogger.log_code()."
  (log-message logger level "── ~A ──~%~A~%────────" title content))

(defun log-task (logger content subtitle &key title (level +log-level-info+))
  "Log a new task panel.
Corresponds to Python's AgentLogger.log_task()."
  (log-message logger level
               "╔══ New run~A ══╗~%~A~%╚══ ~A ══╝"
               (if title (format nil " - ~A" title) "")
               (smolagents/utils:sanitize-for-rich content)
               (smolagents/utils:sanitize-for-rich subtitle)))

(defun log-markdown (logger content &key title (level +log-level-info+))
  "Log markdown content with an optional title.
Corresponds to Python's AgentLogger.log_markdown()."
  (if title
      (log-message logger level "── ~A ──~%~A" title content)
      (log-message logger level "~A" content)))

;;;; ============================================================
;;;; Monitor
;;;; ============================================================
;;;; Corresponds to Python's Monitor class.
;;;; Aggregates token usage and timing across agent steps.

(defstruct (monitor
            (:constructor make-monitor (&key tracked-model logger)))
  "Aggregates token usage and timing metrics across agent steps.
Corresponds to Python's Monitor class.

TRACKED-MODEL - the model being monitored (for reference)
LOGGER - the agent-logger to output metrics
STEP-DURATIONS - list of step duration values
TOTAL-INPUT-TOKEN-COUNT - cumulative input tokens
TOTAL-OUTPUT-TOKEN-COUNT - cumulative output tokens"
  (tracked-model nil)
  (logger nil :type (or null agent-logger))
  (step-durations '() :type list)
  (total-input-token-count 0 :type integer)
  (total-output-token-count 0 :type integer))

(defun monitor-get-total-token-counts (monitor)
  "Get the total token counts as a TokenUsage instance.
Corresponds to Python's Monitor.get_total_token_counts()."
  (make-token-usage :input-tokens (monitor-total-input-token-count monitor)
                    :output-tokens (monitor-total-output-token-count monitor)))

(defun monitor-reset (monitor)
  "Reset all metrics to zero.
Corresponds to Python's Monitor.reset()."
  (log:debug "Resetting monitor metrics")
  (setf (monitor-step-durations monitor) '()
        (monitor-total-input-token-count monitor) 0
        (monitor-total-output-token-count monitor) 0))

(defun monitor-update-metrics (monitor step-log)
  "Update the monitor metrics from a step log.
STEP-LOG should be an alist or struct with :timing and :token-usage fields.
Corresponds to Python's Monitor.update_metrics().

This method:
1. Extracts and records step duration
2. Updates cumulative token counts
3. Logs a summary line through the logger"
  ;; Step duration - we expect step-log to have timing-duration and token-usage accessors
  ;; These will be provided by the memory module's action-step struct
  (let* ((duration (funcall 'timing-duration (funcall 'action-step-timing step-log)))
         (step-count (1+ (length (monitor-step-durations monitor)))))
    (push duration (monitor-step-durations monitor))
    (let ((console-output (format nil "[Step ~D: Duration ~,2F seconds" step-count duration)))
      ;; Update token counts if available
      (let ((token-usage (funcall 'action-step-token-usage step-log)))
        (when token-usage
          (incf (monitor-total-input-token-count monitor)
                (token-usage-input-tokens token-usage))
          (incf (monitor-total-output-token-count monitor)
                (token-usage-output-tokens token-usage))
          (setf console-output
                (format nil "~A| Input tokens: ~:D | Output tokens: ~:D"
                        console-output
                        (monitor-total-input-token-count monitor)
                        (monitor-total-output-token-count monitor)))))
      (setf console-output (format nil "~A]" console-output))
      (log:info "~A" console-output)
      (when (monitor-logger monitor)
        (log-message (monitor-logger monitor) +log-level-info+ "~A" console-output)))))
