;;;; test-memory.lisp --- Tests for the memory module
;;;;
;;;; Tests correspond to Python's tests/test_memory.py.
;;;; Uses FiveAM testing framework.

(in-package #:smolagents-tests)

(def-suite memory-tests
  :description "Tests for smolagents/memory module"
  :in smolagents-tests)

(in-suite memory-tests)

;;;; ============================================================
;;;; ToolCall Tests
;;;; ============================================================

(test tool-call-creation
  "Test ToolCall creation."
  (let ((tc (smolagents/memory:make-tool-call
             :name "search"
             :arguments '((:query . "test"))
             :id "tc_001")))
    (is (string= "search" (smolagents/memory:tool-call-name tc)))
    (is (string= "tc_001" (smolagents/memory:tool-call-id tc)))
    (is (listp (smolagents/memory:tool-call-arguments tc)))))

(test tool-call-to-alist
  "Test ToolCall serialization."
  (let* ((tc (smolagents/memory:make-tool-call
              :name "search"
              :arguments '((:query . "test"))
              :id "tc_001"))
         (alist (smolagents/memory:tool-call-to-alist tc)))
    (is (string= "tc_001" (cdr (assoc :id alist))))
    (is (string= "function" (cdr (assoc :type alist))))
    (is (assoc :function alist))))

;;;; ============================================================
;;;; ActionStep Tests
;;;; ============================================================

(test action-step-creation
  "Test ActionStep creation with basic fields."
  (let ((step (smolagents/memory:make-action-step
               :step-number 1
               :timing (smolagents/monitoring:make-timing :start-time 1.0))))
    (is (= 1 (smolagents/memory:action-step-step-number step)))
    (is (null (smolagents/memory:action-step-model-output step)))
    (is (null (smolagents/memory:action-step-error step)))
    (is (not (smolagents/memory:action-step-is-final-answer step)))))

(test action-step-to-messages
  "Test ActionStep to-messages conversion."
  (let ((step (smolagents/memory:make-action-step
               :step-number 1
               :timing (smolagents/monitoring:make-timing :start-time 1.0)
               :model-output "I will search for the answer."
               :observations "Search returned: 42")))
    (let ((messages (smolagents/memory:memory-step-to-messages step)))
      ;; Should have at least the model output and observation messages
      (is (>= (length messages) 2)))))

;;;; ============================================================
;;;; TaskStep Tests
;;;; ============================================================

(test task-step-creation
  "Test TaskStep creation."
  (let ((step (smolagents/memory:make-task-step :task "Find the answer to life")))
    (is (string= "Find the answer to life" (smolagents/memory:task-step-task step)))))

(test task-step-to-messages
  "Test TaskStep to-messages conversion."
  (let* ((step (smolagents/memory:make-task-step :task "Find the answer"))
         (messages (smolagents/memory:memory-step-to-messages step)))
    (is (= 1 (length messages)))
    (is (string= smolagents/models:+role-user+
                 (smolagents/models:chat-message-role (first messages))))))

;;;; ============================================================
;;;; SystemPromptStep Tests
;;;; ============================================================

(test system-prompt-step-creation
  "Test SystemPromptStep creation."
  (let ((step (smolagents/memory:make-system-prompt-step :system-prompt "You are a helpful agent.")))
    (is (string= "You are a helpful agent."
                  (smolagents/memory:system-prompt-step-system-prompt step)))))

(test system-prompt-step-to-messages
  "Test SystemPromptStep to-messages conversion."
  (let* ((step (smolagents/memory:make-system-prompt-step :system-prompt "You are helpful."))
         (messages (smolagents/memory:memory-step-to-messages step)))
    (is (= 1 (length messages)))
    (is (string= smolagents/models:+role-system+
                 (smolagents/models:chat-message-role (first messages))))))

(test system-prompt-step-summary-mode
  "Test SystemPromptStep returns empty in summary mode."
  (let* ((step (smolagents/memory:make-system-prompt-step :system-prompt "You are helpful."))
         (messages (smolagents/memory:memory-step-to-messages step :summary-mode t)))
    (is (= 0 (length messages)))))

;;;; ============================================================
;;;; PlanningStep Tests
;;;; ============================================================

(test planning-step-creation
  "Test PlanningStep creation."
  (let ((step (smolagents/memory:make-planning-step
               :plan "Step 1: Search. Step 2: Analyze."
               :timing (smolagents/monitoring:make-timing :start-time 1.0))))
    (is (string= "Step 1: Search. Step 2: Analyze." (smolagents/memory:planning-step-plan step)))))

(test planning-step-to-messages
  "Test PlanningStep to-messages generates assistant + user messages."
  (let* ((step (smolagents/memory:make-planning-step
                :plan "My plan"
                :timing (smolagents/monitoring:make-timing :start-time 1.0)))
         (messages (smolagents/memory:memory-step-to-messages step)))
    ;; Should produce 2 messages: assistant (plan) + user (proceed)
    (is (= 2 (length messages)))
    (is (string= smolagents/models:+role-assistant+
                 (smolagents/models:chat-message-role (first messages))))
    (is (string= smolagents/models:+role-user+
                 (smolagents/models:chat-message-role (second messages))))))

;;;; ============================================================
;;;; AgentMemory Tests
;;;; ============================================================

(test agent-memory-creation
  "Test AgentMemory creation."
  (let ((memory (smolagents/memory:make-agent-memory :system-prompt "You are helpful.")))
    (is (string= "You are helpful." (smolagents/memory:agent-memory-system-prompt memory)))
    (is (null (smolagents/memory:agent-memory-steps memory)))))

(test agent-memory-reset
  "Test AgentMemory reset clears steps but keeps system prompt."
  (let ((memory (smolagents/memory:make-agent-memory :system-prompt "You are helpful.")))
    (push (smolagents/memory:make-task-step :task "test")
          (smolagents/memory:agent-memory-steps memory))
    (is (= 1 (length (smolagents/memory:agent-memory-steps memory))))
    (smolagents/memory:agent-memory-reset memory)
    (is (= 0 (length (smolagents/memory:agent-memory-steps memory))))
    (is (string= "You are helpful." (smolagents/memory:agent-memory-system-prompt memory)))))

(test agent-memory-get-full-steps-empty
  "Test AgentMemory get-full-steps returns empty list when no steps."
  (let ((memory (smolagents/memory:make-agent-memory :system-prompt "test")))
    (is (null (smolagents/memory:agent-memory-get-full-steps memory)))))

(test agent-memory-return-full-code
  "Test AgentMemory return-full-code concatenates code actions."
  (let ((memory (smolagents/memory:make-agent-memory :system-prompt "test")))
    (push (smolagents/memory:make-action-step
           :step-number 1
           :timing (smolagents/monitoring:make-timing :start-time 1.0)
           :code-action "x = 1")
          (smolagents/memory:agent-memory-steps memory))
    (push (smolagents/memory:make-action-step
           :step-number 2
           :timing (smolagents/monitoring:make-timing :start-time 2.0)
           :code-action "y = 2")
          (smolagents/memory:agent-memory-steps memory))
    (let ((code (smolagents/memory:agent-memory-return-full-code memory)))
      (is (search "x = 1" code))
      (is (search "y = 2" code)))))

;;;; ============================================================
;;;; CallbackRegistry Tests
;;;; ============================================================

(test callback-registry-creation
  "Test CallbackRegistry creation."
  (let ((registry (smolagents/memory:make-callback-registry)))
    (is (not (null registry)))))

(test callback-registry-register-and-invoke
  "Test registering and invoking callbacks."
  (let ((registry (smolagents/memory:make-callback-registry))
        (called nil))
    (smolagents/memory:register-callback
     registry 'smolagents/memory:task-step
     (lambda (step) (setf called (smolagents/memory:task-step-task step))))
    (let ((step (smolagents/memory:make-task-step :task "test task")))
      (smolagents/memory:invoke-callbacks registry step)
      (is (string= "test task" called)))))
