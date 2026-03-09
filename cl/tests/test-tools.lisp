;;;; test-tools.lisp --- Tests for the tools module
;;;;
;;;; Tests correspond to Python's tests/test_tools.py.
;;;; Uses FiveAM testing framework.

(in-package #:smolagents-tests)

(def-suite tools-tests
  :description "Tests for smolagents/tools module"
  :in smolagents-tests)

(in-suite tools-tests)

;;;; ============================================================
;;;; Test Tool Implementation
;;;; ============================================================
;;;; Create a simple test tool for use in tests.

(defclass test-echo-tool (smolagents/tools:tool)
  ()
  (:default-initargs
   :name "echo"
   :description "Echoes the input back."
   :inputs '(("message" . ((:type . "string")
                            (:description . "The message to echo"))))
   :output-type "string")
  (:documentation "Simple echo tool for testing."))

(defmethod smolagents/tools:tool-forward ((tool test-echo-tool) &rest args &key message)
  "Echo the message back."
  (declare (ignore args))
  (format nil "Echo: ~A" message))

(defclass test-optional-tool (smolagents/tools:tool)
  ()
  (:default-initargs
   :name "optional_test"
   :description "Tool with optional parameter."
   :inputs '(("required_param" . ((:type . "string")
                                   (:description . "Required parameter")))
             ("optional_param" . ((:type . "string")
                                   (:description . "Optional parameter")
                                   (:optional . t))))
   :output-type "string")
  (:documentation "Tool with optional parameter for testing."))

(defmethod smolagents/tools:tool-forward ((tool test-optional-tool) &rest args &key required-param optional-param)
  (declare (ignore args))
  (format nil "~A ~A" required-param (or optional-param "default")))

;;;; ============================================================
;;;; Tool Creation Tests
;;;; ============================================================

(test tool-creation
  "Test tool creation with name and description."
  (let ((tool (make-instance 'test-echo-tool)))
    (is (string= "echo" (smolagents/tools:tool-name tool)))
    (is (string= "Echoes the input back." (smolagents/tools:tool-description tool)))
    (is (string= "string" (smolagents/tools:tool-output-type tool)))))

(test tool-inputs
  "Test tool inputs are correctly defined."
  (let ((tool (make-instance 'test-echo-tool)))
    (is (= 1 (length (smolagents/tools:tool-inputs tool))))
    (let ((input (first (smolagents/tools:tool-inputs tool))))
      (is (string= "message" (car input)))
      (is (string= "string" (cdr (assoc :type (cdr input))))))))

;;;; ============================================================
;;;; Tool Forward Tests
;;;; ============================================================

(test tool-forward-basic
  "Test tool forward execution."
  (let ((tool (make-instance 'test-echo-tool)))
    (is (string= "Echo: hello"
                  (smolagents/tools:tool-forward tool :message "hello")))))

;;;; ============================================================
;;;; Tool Validation Tests
;;;; ============================================================

(test validate-tool-arguments-valid
  "Test validate-tool-arguments with valid arguments."
  (let ((tool (make-instance 'test-echo-tool)))
    (is (smolagents/tools:validate-tool-arguments
         tool '(("message" . "hello"))))))

(test validate-tool-arguments-missing-required
  "Test validate-tool-arguments signals error on missing required argument."
  (let ((tool (make-instance 'test-echo-tool)))
    (signals smolagents/utils:agent-tool-call-error
      (smolagents/tools:validate-tool-arguments tool '()))))

(test validate-tool-arguments-optional-missing
  "Test validate-tool-arguments allows missing optional arguments."
  (let ((tool (make-instance 'test-optional-tool)))
    (is (smolagents/tools:validate-tool-arguments
         tool '(("required_param" . "value"))))))

;;;; ============================================================
;;;; Tool Serialization Tests
;;;; ============================================================

(test tool-to-alist
  "Test tool serialization to alist for LLM function calling."
  (let* ((tool (make-instance 'test-echo-tool))
         (alist (smolagents/tools:tool-to-alist tool)))
    (is (string= "function" (cdr (assoc :type alist))))
    (let ((fn (cdr (assoc :function alist))))
      (is (string= "echo" (cdr (assoc :name fn))))
      (is (string= "Echoes the input back." (cdr (assoc :description fn)))))))

;;;; ============================================================
;;;; Call Tool Tests
;;;; ============================================================

(test call-tool-basic
  "Test call-tool helper function."
  (let ((tool (make-instance 'test-echo-tool)))
    (is (string= "Echo: world"
                  (smolagents/tools:call-tool tool '(("message" . "world")))))))

;;;; ============================================================
;;;; FinalAnswerTool Tests
;;;; ============================================================

(test final-answer-tool-creation
  "Test FinalAnswerTool creation."
  (let ((tool (make-instance 'smolagents/default-tools:final-answer-tool)))
    (is (string= "final_answer" (smolagents/tools:tool-name tool)))
    (is (string= "any" (smolagents/tools:tool-output-type tool)))))

(test final-answer-tool-forward
  "Test FinalAnswerTool passes through the answer."
  (let ((tool (make-instance 'smolagents/default-tools:final-answer-tool)))
    (is (string= "42" (smolagents/tools:tool-forward tool :answer "42")))
    (is (= 42 (smolagents/tools:tool-forward tool :answer 42)))))
