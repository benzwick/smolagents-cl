;;;; memory.lisp --- Agent memory management for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/memory.py.
;;;; It provides:
;;;;   - ToolCall: represents a tool invocation within a step
;;;;   - MemoryStep: base class for all step types
;;;;   - ActionStep: a step where the agent takes an action
;;;;   - PlanningStep: a step where the agent creates/updates a plan
;;;;   - TaskStep: a step that introduces a new task
;;;;   - SystemPromptStep: holds the system prompt
;;;;   - FinalAnswerStep: marks the final answer
;;;;   - AgentMemory: manages the full sequence of steps
;;;;   - CallbackRegistry: manages callbacks for step events
;;;;
;;;; The memory system tracks the agent's entire execution history,
;;;; enabling replay, serialization, and step-by-step inspection.

(in-package #:smolagents/memory)

;;;; ============================================================
;;;; ToolCall
;;;; ============================================================
;;;; Corresponds to Python's ToolCall dataclass in memory.py.
;;;; Note: This is distinct from ChatMessageToolCall in models.py.
;;;; ToolCall is the memory representation; ChatMessageToolCall is the
;;;; API-level representation.

(defstruct (tool-call
            (:constructor make-tool-call (&key name arguments id)))
  "Represents a tool invocation within an agent step.
Corresponds to Python's ToolCall dataclass.

NAME - name of the tool that was called
ARGUMENTS - arguments passed to the tool (arbitrary data)
ID - unique identifier for this tool call"
  (name "" :type string)
  (arguments nil)
  (id "" :type string))

(defun tool-call-to-alist (tc)
  "Convert a tool-call to an alist for serialization.
Corresponds to Python's ToolCall.dict(). Matches the OpenAI function call format."
  `((:id . ,(tool-call-id tc))
    (:type . "function")
    (:function . ((:name . ,(tool-call-name tc))
                  (:arguments . ,(smolagents/utils:make-json-serializable
                                  (tool-call-arguments tc)))))))

;;;; ============================================================
;;;; Memory Step Base
;;;; ============================================================
;;;; Corresponds to Python's MemoryStep dataclass.

(defclass memory-step ()
  ()
  (:documentation "Base class for all memory step types.
Corresponds to Python's MemoryStep dataclass.
Subclasses represent different kinds of steps the agent can take."))

(defgeneric memory-step-to-alist (step)
  (:documentation "Convert a memory step to an alist for serialization.
Corresponds to Python's MemoryStep.dict().")
  (:method ((step memory-step))
    ;; Default implementation - subclasses should override
    '()))

(defgeneric memory-step-to-messages (step &key summary-mode)
  (:documentation "Convert a memory step to a list of ChatMessage instances.
Used to reconstruct the conversation for the LLM.
Corresponds to Python's MemoryStep.to_messages().

SUMMARY-MODE - if T, produce a condensed version (omit verbose fields)")
  (:method ((step memory-step) &key summary-mode)
    (declare (ignore summary-mode))
    '()))

;;;; ============================================================
;;;; ActionStep
;;;; ============================================================
;;;; Corresponds to Python's ActionStep dataclass.
;;;; This is the most complex step type, representing a full agent action
;;;; cycle: model input -> model output -> tool calls -> observations.

(defstruct (action-step
            (:include memory-step)
            (:constructor make-action-step
                (&key step-number timing
                      model-input-messages tool-calls error
                      model-output-message model-output
                      code-action observations observations-images
                      action-output token-usage is-final-answer)))
  "A step where the agent takes an action (calls a tool or executes code).
Corresponds to Python's ActionStep dataclass.

This is the most common step type and contains:
- Model I/O (input messages, output message, raw output)
- Tool interactions (tool calls, observations)
- Code execution (code action, action output)
- Metadata (step number, timing, token usage, error status)"
  (step-number 0 :type integer)
  (timing nil :type (or null smolagents/monitoring:timing))
  (model-input-messages nil :type list)     ; list of ChatMessage
  (tool-calls nil :type list)               ; list of tool-call
  (error nil)                               ; agent-error condition or nil
  (model-output-message nil)                ; ChatMessage
  (model-output nil)                        ; string or list
  (code-action nil :type (or null string))  ; extracted code
  (observations nil :type (or null string)) ; tool/execution observations
  (observations-images nil :type list)      ; list of images (future use)
  (action-output nil)                       ; output from code/tool execution
  (token-usage nil :type (or null smolagents/monitoring:token-usage))
  (is-final-answer nil :type boolean))

(defmethod memory-step-to-alist ((step action-step))
  "Convert an action step to an alist for serialization.
Corresponds to Python's ActionStep.dict()."
  `((:step-number . ,(action-step-step-number step))
    (:timing . ,(when (action-step-timing step)
                  (smolagents/monitoring:timing-to-alist (action-step-timing step))))
    (:model-input-messages . ,(when (action-step-model-input-messages step)
                                (mapcar (lambda (msg)
                                          (smolagents/utils:make-json-serializable
                                           (smolagents/models:get-dict-from-nested-dataclasses msg)))
                                        (action-step-model-input-messages step))))
    (:tool-calls . ,(if (action-step-tool-calls step)
                        (mapcar #'tool-call-to-alist (action-step-tool-calls step))
                        #()))
    (:error . ,(when (action-step-error step)
                 (smolagents/utils:error-to-alist (action-step-error step))))
    (:model-output-message . ,(when (action-step-model-output-message step)
                                (smolagents/utils:make-json-serializable
                                 (smolagents/models:get-dict-from-nested-dataclasses
                                  (action-step-model-output-message step)))))
    (:model-output . ,(action-step-model-output step))
    (:code-action . ,(action-step-code-action step))
    (:observations . ,(action-step-observations step))
    (:action-output . ,(smolagents/utils:make-json-serializable (action-step-action-output step)))
    (:token-usage . ,(when (action-step-token-usage step)
                       (smolagents/monitoring:token-usage-to-alist (action-step-token-usage step))))
    (:is-final-answer . ,(action-step-is-final-answer step))))

(defmethod memory-step-to-messages ((step action-step) &key summary-mode)
  "Convert an action step to chat messages for conversation reconstruction.
Corresponds to Python's ActionStep.to_messages()."
  (let ((messages '()))
    ;; 1. Model output (assistant message) - skip in summary mode
    (when (and (action-step-model-output step) (not summary-mode))
      (push (smolagents/models:make-chat-message
             :role smolagents/models:+role-assistant+
             :content `(((:type . "text")
                         (:text . ,(string-trim '(#\Space #\Newline #\Tab)
                                                (action-step-model-output step))))))
            messages))
    ;; 2. Tool calls
    (when (action-step-tool-calls step)
      (push (smolagents/models:make-chat-message
             :role smolagents/models:+role-tool-call+
             :content `(((:type . "text")
                         (:text . ,(format nil "Calling tools:~%~A"
                                           (mapcar #'tool-call-to-alist
                                                   (action-step-tool-calls step)))))))
            messages))
    ;; 3. Observation images (if any)
    (when (action-step-observations-images step)
      (push (smolagents/models:make-chat-message
             :role smolagents/models:+role-user+
             :content (mapcar (lambda (image)
                                `((:type . "image") (:image . ,image)))
                              (action-step-observations-images step)))
            messages))
    ;; 4. Observations (tool response)
    (when (action-step-observations step)
      (push (smolagents/models:make-chat-message
             :role smolagents/models:+role-tool-response+
             :content `(((:type . "text")
                         (:text . ,(format nil "Observation:~%~A"
                                           (action-step-observations step))))))
            messages))
    ;; 5. Error (tool response with error)
    (when (action-step-error step)
      (let* ((error-message (format nil "Error:~%~A~%Now let's retry: take care not to repeat previous errors! ~
                                        If you have retried several times, try a completely different approach.~%"
                                    (action-step-error step)))
             (message-content (if (action-step-tool-calls step)
                                  (format nil "Call id: ~A~%~A"
                                          (tool-call-id (first (action-step-tool-calls step)))
                                          error-message)
                                  error-message)))
        (push (smolagents/models:make-chat-message
               :role smolagents/models:+role-tool-response+
               :content `(((:type . "text") (:text . ,message-content))))
              messages)))
    ;; Return in correct order (we pushed in reverse)
    (nreverse messages)))

;;;; ============================================================
;;;; PlanningStep
;;;; ============================================================
;;;; Corresponds to Python's PlanningStep dataclass.

(defstruct (planning-step
            (:include memory-step)
            (:constructor make-planning-step
                (&key model-input-messages model-output-message plan timing token-usage)))
  "A step where the agent creates or updates its plan.
Corresponds to Python's PlanningStep dataclass."
  (model-input-messages nil :type list)
  (model-output-message nil)
  (plan "" :type string)
  (timing nil :type (or null smolagents/monitoring:timing))
  (token-usage nil :type (or null smolagents/monitoring:token-usage)))

(defmethod memory-step-to-alist ((step planning-step))
  `((:model-input-messages . ,(when (planning-step-model-input-messages step)
                                (mapcar (lambda (msg)
                                          (smolagents/utils:make-json-serializable
                                           (smolagents/models:get-dict-from-nested-dataclasses msg)))
                                        (planning-step-model-input-messages step))))
    (:model-output-message . ,(when (planning-step-model-output-message step)
                                (smolagents/utils:make-json-serializable
                                 (smolagents/models:get-dict-from-nested-dataclasses
                                  (planning-step-model-output-message step)))))
    (:plan . ,(planning-step-plan step))
    (:timing . ,(when (planning-step-timing step)
                  (smolagents/monitoring:timing-to-alist (planning-step-timing step))))
    (:token-usage . ,(when (planning-step-token-usage step)
                       (smolagents/monitoring:token-usage-to-alist (planning-step-token-usage step))))))

(defmethod memory-step-to-messages ((step planning-step) &key summary-mode)
  (if summary-mode
      '()
      (list
       (smolagents/models:make-chat-message
        :role smolagents/models:+role-assistant+
        :content `(((:type . "text")
                    (:text . ,(string-trim '(#\Space #\Newline #\Tab)
                                           (planning-step-plan step))))))
       ;; Second message creates a role change to prevent models from continuing the plan
       (smolagents/models:make-chat-message
        :role smolagents/models:+role-user+
        :content `(((:type . "text")
                    (:text . "Now proceed and carry out this plan.")))))))

;;;; ============================================================
;;;; TaskStep
;;;; ============================================================
;;;; Corresponds to Python's TaskStep dataclass.

(defstruct (task-step
            (:include memory-step)
            (:constructor make-task-step (&key task task-images)))
  "A step that introduces a new task for the agent.
Corresponds to Python's TaskStep dataclass."
  (task "" :type string)
  (task-images nil :type list))

(defmethod memory-step-to-messages ((step task-step) &key summary-mode)
  (declare (ignore summary-mode))
  (let ((content `(((:type . "text")
                    (:text . ,(format nil "New task:~%~A" (task-step-task step)))))))
    (when (task-step-task-images step)
      (dolist (image (task-step-task-images step))
        (push `((:type . "image") (:image . ,image)) (cdr (last content)))))
    (list (smolagents/models:make-chat-message
           :role smolagents/models:+role-user+
           :content content))))

;;;; ============================================================
;;;; SystemPromptStep
;;;; ============================================================
;;;; Corresponds to Python's SystemPromptStep dataclass.

(defstruct (system-prompt-step
            (:include memory-step)
            (:constructor make-system-prompt-step (&key system-prompt)))
  "Holds the system prompt for the agent.
Corresponds to Python's SystemPromptStep dataclass."
  (system-prompt "" :type string))

(defmethod memory-step-to-messages ((step system-prompt-step) &key summary-mode)
  (if summary-mode
      '()
      (list (smolagents/models:make-chat-message
             :role smolagents/models:+role-system+
             :content `(((:type . "text")
                         (:text . ,(system-prompt-step-system-prompt step))))))))

;;;; ============================================================
;;;; FinalAnswerStep
;;;; ============================================================
;;;; Corresponds to Python's FinalAnswerStep dataclass.

(defstruct (final-answer-step
            (:include memory-step)
            (:constructor make-final-answer-step (&key output)))
  "Marks the final answer produced by the agent.
Corresponds to Python's FinalAnswerStep dataclass."
  (output nil))

;;;; ============================================================
;;;; AgentMemory
;;;; ============================================================
;;;; Corresponds to Python's AgentMemory class.
;;;; Manages the complete execution history for an agent run.

(defstruct (agent-memory
            (:constructor make-agent-memory (&key system-prompt
                                            &aux (system-prompt-step
                                                  (make-system-prompt-step
                                                   :system-prompt system-prompt)))))
  "Memory for the agent, containing the system prompt and all steps taken.
Corresponds to Python's AgentMemory class.

This stores the complete execution history including tasks, actions,
planning steps, and the system prompt. It supports:
- Resetting the memory
- Getting succinct or full step representations
- Replaying the execution
- Extracting all code actions

SYSTEM-PROMPT-STEP - the SystemPromptStep holding the system prompt
STEPS - list of steps taken (TaskStep, ActionStep, PlanningStep, etc.)"
  (system-prompt-step nil :type (or null system-prompt-step))
  (steps '() :type list))

(defun agent-memory-system-prompt (memory)
  "Get the system prompt string from the memory."
  (system-prompt-step-system-prompt (agent-memory-system-prompt-step memory)))

(defun agent-memory-reset (memory)
  "Reset the agent's memory, clearing all steps but keeping the system prompt.
Corresponds to Python's AgentMemory.reset()."
  (log:debug "Resetting agent memory (clearing ~D steps)" (length (agent-memory-steps memory)))
  (setf (agent-memory-steps memory) '()))

(defun agent-memory-get-succinct-steps (memory)
  "Return a succinct representation of steps, excluding model input messages.
Corresponds to Python's AgentMemory.get_succinct_steps()."
  (mapcar (lambda (step)
            (remove :model-input-messages (memory-step-to-alist step) :key #'car))
          (agent-memory-steps memory)))

(defun agent-memory-get-full-steps (memory)
  "Return a full representation of all steps.
Corresponds to Python's AgentMemory.get_full_steps()."
  (if (null (agent-memory-steps memory))
      '()
      (mapcar #'memory-step-to-alist (agent-memory-steps memory))))

(defun agent-memory-replay (memory logger &key (detailed nil))
  "Print a pretty replay of the agent's steps.
Corresponds to Python's AgentMemory.replay().

LOGGER - AgentLogger instance for output
DETAILED - if T, also display the full memory at each step (exponential log growth!)"
  (log:info "Replaying agent memory: ~D steps" (length (agent-memory-steps memory)))
  (smolagents/monitoring:log-markdown
   logger (agent-memory-system-prompt memory)
   :title "System prompt"
   :level smolagents/monitoring:+log-level-error+)
  (dolist (step (agent-memory-steps memory))
    (typecase step
      (task-step
       (smolagents/monitoring:log-task
        logger (task-step-task step) ""
        :level smolagents/monitoring:+log-level-error+))
      (action-step
       (smolagents/monitoring:log-rule
        logger (format nil "Step ~D" (action-step-step-number step))
        :level smolagents/monitoring:+log-level-error+)
       (when (and detailed (action-step-model-input-messages step))
         ;; Log input messages at error level for visibility during replay
         (smolagents/monitoring:log-message
          logger smolagents/monitoring:+log-level-error+
          "~A" (action-step-model-input-messages step)))
       (when (action-step-model-output step)
         (smolagents/monitoring:log-markdown
          logger (if (stringp (action-step-model-output step))
                     (action-step-model-output step)
                     (format nil "~A" (action-step-model-output step)))
          :title "Agent output:"
          :level smolagents/monitoring:+log-level-error+)))
      (planning-step
       (smolagents/monitoring:log-rule
        logger "Planning step"
        :level smolagents/monitoring:+log-level-error+)
       (when (and detailed (planning-step-model-input-messages step))
         (smolagents/monitoring:log-message
          logger smolagents/monitoring:+log-level-error+
          "~A" (planning-step-model-input-messages step)))
       (smolagents/monitoring:log-markdown
        logger (planning-step-plan step)
        :title "Agent output:"
        :level smolagents/monitoring:+log-level-error+)))))

(defun agent-memory-return-full-code (memory)
  "Return all code actions from the agent's steps, concatenated.
Corresponds to Python's AgentMemory.return_full_code()."
  (let ((code-blocks
          (loop for step in (agent-memory-steps memory)
                when (and (action-step-p step) (action-step-code-action step))
                  collect (action-step-code-action step))))
    (format nil "~{~A~^~%~%~}" code-blocks)))

;;;; ============================================================
;;;; CallbackRegistry
;;;; ============================================================
;;;; Corresponds to Python's CallbackRegistry class.
;;;; Manages callbacks that fire when specific step types are created.

(defstruct (callback-registry
            (:constructor make-callback-registry ()))
  "Registry for callbacks that are called at each step of agent execution.
Corresponds to Python's CallbackRegistry class.

Callbacks are registered by step class and callback function.
When a step is completed, all matching callbacks are invoked."
  (callbacks (make-hash-table :test 'eq) :type hash-table))

(defun register-callback (registry step-type callback)
  "Register a callback function for a specific step type.
Corresponds to Python's CallbackRegistry.register().

REGISTRY - the callback registry
STEP-TYPE - symbol naming the step type (e.g., 'action-step)
CALLBACK - function to call when a step of this type is completed.
           Receives the step as its first argument, plus optional keyword args."
  (log:debug "Registering callback for step type ~A" step-type)
  (push callback (gethash step-type (callback-registry-callbacks registry) '())))

(defun invoke-callbacks (registry memory-step &rest kwargs)
  "Invoke all registered callbacks for the given step's type.
Corresponds to Python's CallbackRegistry.callback().

Walks the class hierarchy to find all matching callbacks.
Callbacks that accept only one argument get just the step;
callbacks that accept more get the step plus KWARGS."
  (let ((step-type (type-of memory-step)))
    (log:debug "Invoking callbacks for step type ~A" step-type)
    ;; Get callbacks for the exact type and its supertypes
    (dolist (type (list step-type 'memory-step))
      (dolist (cb (gethash type (callback-registry-callbacks registry) '()))
        (handler-case
            ;; Try calling with kwargs first, fall back to step-only
            (if kwargs
                (apply cb memory-step kwargs)
                (funcall cb memory-step))
          (error (e)
            (log:error "Callback error for ~A: ~A" type e)))))))
