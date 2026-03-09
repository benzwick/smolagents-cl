;;;; test-monitoring.lisp --- Tests for the monitoring module
;;;;
;;;; Tests correspond to Python's tests/test_monitoring.py.
;;;; Uses FiveAM testing framework.

(in-package #:smolagents-tests)

(def-suite monitoring-tests
  :description "Tests for smolagents/monitoring module"
  :in smolagents-tests)

(in-suite monitoring-tests)

;;;; ============================================================
;;;; TokenUsage Tests
;;;; ============================================================

(test token-usage-creation
  "Test TokenUsage creation with auto-computed total."
  (let ((usage (smolagents/monitoring:make-token-usage :input-tokens 100 :output-tokens 50)))
    (is (= 100 (smolagents/monitoring:token-usage-input-tokens usage)))
    (is (= 50 (smolagents/monitoring:token-usage-output-tokens usage)))
    (is (= 150 (smolagents/monitoring:token-usage-total-tokens usage)))))

(test token-usage-default
  "Test TokenUsage creation with defaults."
  (let ((usage (smolagents/monitoring:make-token-usage)))
    (is (= 0 (smolagents/monitoring:token-usage-input-tokens usage)))
    (is (= 0 (smolagents/monitoring:token-usage-output-tokens usage)))
    (is (= 0 (smolagents/monitoring:token-usage-total-tokens usage)))))

(test token-usage-to-alist
  "Test TokenUsage serialization to alist."
  (let* ((usage (smolagents/monitoring:make-token-usage :input-tokens 10 :output-tokens 20))
         (alist (smolagents/monitoring:token-usage-to-alist usage)))
    (is (= 10 (cdr (assoc :input-tokens alist))))
    (is (= 20 (cdr (assoc :output-tokens alist))))
    (is (= 30 (cdr (assoc :total-tokens alist))))))

;;;; ============================================================
;;;; Timing Tests
;;;; ============================================================

(test timing-creation
  "Test Timing creation."
  (let ((timing (smolagents/monitoring:make-timing :start-time 1.0)))
    (is (= 1.0 (smolagents/monitoring:timing-start-time timing)))
    (is (null (smolagents/monitoring:timing-end-time timing)))))

(test timing-duration-nil
  "Test Timing duration is NIL when end-time is not set."
  (let ((timing (smolagents/monitoring:make-timing :start-time 1.0)))
    (is (null (smolagents/monitoring:timing-duration timing)))))

(test timing-duration-computed
  "Test Timing duration computation."
  (let ((timing (smolagents/monitoring:make-timing :start-time 1.0 :end-time 3.5)))
    (is (= 2.5 (smolagents/monitoring:timing-duration timing)))))

(test timing-to-alist
  "Test Timing serialization to alist."
  (let* ((timing (smolagents/monitoring:make-timing :start-time 1.0 :end-time 2.0))
         (alist (smolagents/monitoring:timing-to-alist timing)))
    (is (= 1.0 (cdr (assoc :start-time alist))))
    (is (= 2.0 (cdr (assoc :end-time alist))))
    (is (= 1.0 (cdr (assoc :duration alist))))))

;;;; ============================================================
;;;; Log Level Tests
;;;; ============================================================

(test log-level-ordering
  "Test that log levels have correct ordering."
  (is (< smolagents/monitoring:+log-level-off+ smolagents/monitoring:+log-level-error+))
  (is (< smolagents/monitoring:+log-level-error+ smolagents/monitoring:+log-level-info+))
  (is (< smolagents/monitoring:+log-level-info+ smolagents/monitoring:+log-level-debug+)))

;;;; ============================================================
;;;; AgentLogger Tests
;;;; ============================================================

(test agent-logger-creation
  "Test AgentLogger creation with defaults."
  (let ((logger (smolagents/monitoring:make-agent-logger)))
    (is (= smolagents/monitoring:+log-level-info+ (smolagents/monitoring:agent-logger-level logger)))))

(test agent-logger-level-filtering
  "Test that logger filters messages below its level."
  (let* ((output (make-string-output-stream))
         (logger (smolagents/monitoring:make-agent-logger
                  :level smolagents/monitoring:+log-level-error+
                  :stream output)))
    ;; This should be suppressed (info < error threshold)
    (smolagents/monitoring:log-info logger "should not appear")
    (is (string= "" (get-output-stream-string output)))))

(test agent-logger-passes-messages-at-level
  "Test that logger passes messages at or above its level."
  (let* ((output (make-string-output-stream))
         (logger (smolagents/monitoring:make-agent-logger
                  :level smolagents/monitoring:+log-level-info+
                  :stream output)))
    ;; Error is at or above INFO level, should appear
    (smolagents/monitoring:log-error logger "error message")
    (let ((result (get-output-stream-string output)))
      (is (search "error message" result)))))

;;;; ============================================================
;;;; Monitor Tests
;;;; ============================================================

(test monitor-creation
  "Test Monitor creation with defaults."
  (let ((monitor (smolagents/monitoring:make-monitor)))
    (is (= 0 (smolagents/monitoring:monitor-total-input-token-count monitor)))
    (is (= 0 (smolagents/monitoring:monitor-total-output-token-count monitor)))
    (is (null (smolagents/monitoring:monitor-step-durations monitor)))))

(test monitor-reset
  "Test Monitor reset clears all metrics."
  (let ((monitor (smolagents/monitoring:make-monitor)))
    (setf (smolagents/monitoring:monitor-total-input-token-count monitor) 100)
    (setf (smolagents/monitoring:monitor-total-output-token-count monitor) 50)
    (push 1.5 (smolagents/monitoring:monitor-step-durations monitor))
    (smolagents/monitoring:monitor-reset monitor)
    (is (= 0 (smolagents/monitoring:monitor-total-input-token-count monitor)))
    (is (= 0 (smolagents/monitoring:monitor-total-output-token-count monitor)))
    (is (null (smolagents/monitoring:monitor-step-durations monitor)))))

(test monitor-get-total-token-counts
  "Test Monitor get-total-token-counts returns a TokenUsage."
  (let ((monitor (smolagents/monitoring:make-monitor)))
    (setf (smolagents/monitoring:monitor-total-input-token-count monitor) 100)
    (setf (smolagents/monitoring:monitor-total-output-token-count monitor) 50)
    (let ((usage (smolagents/monitoring:monitor-get-total-token-counts monitor)))
      (is (= 100 (smolagents/monitoring:token-usage-input-tokens usage)))
      (is (= 50 (smolagents/monitoring:token-usage-output-tokens usage)))
      (is (= 150 (smolagents/monitoring:token-usage-total-tokens usage))))))
