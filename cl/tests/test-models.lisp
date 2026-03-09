;;;; test-models.lisp --- Tests for the models module
;;;;
;;;; Tests correspond to Python's tests/test_models.py.
;;;; Uses FiveAM testing framework.

(in-package #:smolagents-tests)

(def-suite models-tests
  :description "Tests for smolagents/models module"
  :in smolagents-tests)

(in-suite models-tests)

;;;; ============================================================
;;;; Message Role Tests
;;;; ============================================================

(test message-roles-defined
  "Test that all message roles are defined as strings."
  (is (string= "user" smolagents/models:+role-user+))
  (is (string= "assistant" smolagents/models:+role-assistant+))
  (is (string= "system" smolagents/models:+role-system+))
  (is (string= "tool-call" smolagents/models:+role-tool-call+))
  (is (string= "tool-response" smolagents/models:+role-tool-response+)))

;;;; ============================================================
;;;; ChatMessage Tests
;;;; ============================================================

(test chat-message-creation
  "Test ChatMessage creation with basic fields."
  (let ((msg (smolagents/models:make-chat-message
              :role smolagents/models:+role-user+
              :content "Hello")))
    (is (string= "user" (smolagents/models:chat-message-role msg)))
    (is (string= "Hello" (smolagents/models:chat-message-content msg)))
    (is (null (smolagents/models:chat-message-tool-calls msg)))
    (is (null (smolagents/models:chat-message-raw msg)))
    (is (null (smolagents/models:chat-message-token-usage msg)))))

(test chat-message-with-token-usage
  "Test ChatMessage with token usage."
  (let* ((usage (smolagents/monitoring:make-token-usage :input-tokens 10 :output-tokens 5))
         (msg (smolagents/models:make-chat-message
               :role smolagents/models:+role-assistant+
               :content "Response"
               :token-usage usage)))
    (is (not (null (smolagents/models:chat-message-token-usage msg))))
    (is (= 10 (smolagents/monitoring:token-usage-input-tokens
               (smolagents/models:chat-message-token-usage msg))))))

(test chat-message-to-alist
  "Test ChatMessage serialization to alist."
  (let* ((msg (smolagents/models:make-chat-message
               :role smolagents/models:+role-user+
               :content "Hello"))
         (alist (smolagents/models:chat-message-to-alist msg)))
    (is (string= "user" (cdr (assoc :role alist))))
    (is (string= "Hello" (cdr (assoc :content alist))))))

;;;; ============================================================
;;;; Tool Call Tests
;;;; ============================================================

(test tool-call-creation
  "Test ChatMessageToolCall creation."
  (let* ((fn (smolagents/models:make-chat-message-tool-call-function
              :name "search"
              :arguments '((:query . "test"))))
         (tc (smolagents/models:make-chat-message-tool-call
              :function fn
              :id "call_123"
              :type "function")))
    (is (string= "call_123" (smolagents/models:chat-message-tool-call-id tc)))
    (is (string= "function" (smolagents/models:chat-message-tool-call-type tc)))
    (is (string= "search"
                  (smolagents/models:chat-message-tool-call-function-name
                   (smolagents/models:chat-message-tool-call-function tc))))))

;;;; ============================================================
;;;; Utility Function Tests
;;;; ============================================================

(test remove-content-after-stop-sequences-nil
  "Test remove-content-after-stop-sequences with NIL content."
  (is (null (smolagents/models:remove-content-after-stop-sequences nil '("stop")))))

(test remove-content-after-stop-sequences-no-stops
  "Test remove-content-after-stop-sequences with NIL stop sequences."
  (is (string= "hello" (smolagents/models:remove-content-after-stop-sequences "hello" nil))))

(test remove-content-after-stop-sequences-found
  "Test remove-content-after-stop-sequences trims at stop sequence."
  (is (string= "hello " (smolagents/models:remove-content-after-stop-sequences
                          "hello STOP world" '("STOP")))))

(test remove-content-after-stop-sequences-not-found
  "Test remove-content-after-stop-sequences returns full content when no stop found."
  (is (string= "hello world" (smolagents/models:remove-content-after-stop-sequences
                               "hello world" '("STOP")))))

(test parse-json-if-needed-non-json
  "Test parse-json-if-needed with non-JSON string."
  (is (string= "hello" (smolagents/models:parse-json-if-needed "hello"))))

(test parse-json-if-needed-json-object
  "Test parse-json-if-needed with JSON string."
  (let ((result (smolagents/models:parse-json-if-needed "{\"key\": \"value\"}")))
    (is (listp result))
    (is (string= "value" (cdr (assoc :key result))))))

(test parse-json-if-needed-non-string
  "Test parse-json-if-needed with non-string input."
  (is (= 42 (smolagents/models:parse-json-if-needed 42))))
