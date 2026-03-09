;;;; agents.lisp --- Core agent logic for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/agents.py.
;;;; It provides:
;;;;   - PromptTemplates: structured prompt template definitions
;;;;   - RunResult: result object from agent execution
;;;;   - MultiStepAgent: abstract base class implementing the ReAct loop
;;;;   - ToolCallingAgent: agent that uses function calling
;;;;   - CodeAgent: agent that generates and executes code
;;;;
;;;; The ReAct (Reasoning + Acting) loop:
;;;;   1. Agent receives task
;;;;   2. Agent reasons about what to do (LLM generates thought + action)
;;;;   3. Action is executed (tool call or code execution)
;;;;   4. Observation is recorded
;;;;   5. Repeat until final_answer is called or max steps reached
;;;;
;;;; Key differences from Python:
;;;;   - No streaming support in initial port (Generator-based in Python)
;;;;   - No Gradio UI integration
;;;;   - No Hub serialization (push/pull agents)
;;;;   - No sandboxed code execution (LocalPythonExecutor, E2B, Docker, etc.)
;;;;   - Simplified CodeAgent (no actual code execution - placeholder)
;;;;   - Focus is on ToolCallingAgent as the primary agent type
;;;;
;;;; The Python MultiStepAgent is ~700 lines. This initial port implements
;;;; the core loop and will be expanded incrementally.

(in-package #:smolagents/agents)

;;;; ============================================================
;;;; Prompt Templates
;;;; ============================================================
;;;; Corresponds to Python's PromptTemplates, PlanningPromptTemplate, etc.
;;;; Using alists instead of TypedDicts.

(defun make-planning-prompt-template (&key (initial-plan "") (update-plan-pre-messages "") (update-plan-post-messages ""))
  "Create a planning prompt template alist.
Corresponds to Python's PlanningPromptTemplate TypedDict."
  `((:initial-plan . ,initial-plan)
    (:update-plan-pre-messages . ,update-plan-pre-messages)
    (:update-plan-post-messages . ,update-plan-post-messages)))

(defun make-managed-agent-prompt-template (&key (task "") (report ""))
  "Create a managed agent prompt template alist.
Corresponds to Python's ManagedAgentPromptTemplate TypedDict."
  `((:task . ,task)
    (:report . ,report)))

(defun make-final-answer-prompt-template (&key (pre-messages "") (post-messages ""))
  "Create a final answer prompt template alist.
Corresponds to Python's FinalAnswerPromptTemplate TypedDict."
  `((:pre-messages . ,pre-messages)
    (:post-messages . ,post-messages)))

(defun make-prompt-templates (&key (system-prompt "")
                                   (planning (make-planning-prompt-template))
                                   (managed-agent (make-managed-agent-prompt-template))
                                   (final-answer (make-final-answer-prompt-template)))
  "Create a complete prompt templates alist.
Corresponds to Python's PromptTemplates TypedDict."
  `((:system-prompt . ,system-prompt)
    (:planning . ,planning)
    (:managed-agent . ,managed-agent)
    (:final-answer . ,final-answer)))

(defparameter +empty-prompt-templates+
  (make-prompt-templates)
  "Empty prompt templates used as default.
Corresponds to Python's EMPTY_PROMPT_TEMPLATES.")

;;;; ============================================================
;;;; RunResult
;;;; ============================================================
;;;; Corresponds to Python's RunResult dataclass.

(defstruct (run-result
            (:constructor make-run-result
                (&key output state steps token-usage timing)))
  "Holds extended information about an agent run.
Corresponds to Python's RunResult dataclass.

OUTPUT - the final output of the agent run
STATE - 'success' or 'max-steps-error'
STEPS - list of step alists (the agent's memory)
TOKEN-USAGE - total token usage for the run
TIMING - timing information (start, end, duration)"
  (output nil)
  (state "success" :type string)
  (steps '() :type list)
  (token-usage nil :type (or null smolagents/monitoring:token-usage))
  (timing nil :type (or null smolagents/monitoring:timing)))

(defun run-result-to-alist (result)
  "Convert a RunResult to an alist for serialization.
Corresponds to Python's RunResult.dict()."
  `((:output . ,(run-result-output result))
    (:state . ,(run-result-state result))
    (:steps . ,(run-result-steps result))
    (:token-usage . ,(when (run-result-token-usage result)
                       (smolagents/monitoring:token-usage-to-alist (run-result-token-usage result))))
    (:timing . ,(when (run-result-timing result)
                  (smolagents/monitoring:timing-to-alist (run-result-timing result))))))

;;;; ============================================================
;;;; Template Rendering
;;;; ============================================================

(defun populate-template (template variables)
  "Render a template string with variable substitution.
Corresponds to Python's populate_template() which uses Jinja2.

In this initial CL port, we use simple string substitution
with {{variable_name}} patterns. A full template engine can
be added later if needed (see ROADMAP.md).

TEMPLATE - string with {{variable_name}} placeholders
VARIABLES - alist of (name . value) pairs"
  (log:debug "Populating template with ~D variables" (length variables))
  (let ((result template))
    (dolist (var variables)
      (let ((pattern (format nil "{{~A}}" (car var)))
            (value (format nil "~A" (cdr var))))
        (setf result (cl-ppcre:regex-replace-all
                      (cl-ppcre:quote-meta-chars pattern)
                      result value))))
    result))

;;;; ============================================================
;;;; MultiStepAgent Base Class
;;;; ============================================================
;;;; Corresponds to Python's MultiStepAgent ABC.
;;;; This implements the core ReAct loop.

(defclass multi-step-agent ()
  ((agent-name :accessor agent-name
               :type string
               :documentation "The class name of this agent (for logging).")
   (model :initarg :model
          :accessor agent-model
          :documentation "The LLM model used for reasoning.")
   (prompt-templates :initarg :prompt-templates
                     :accessor agent-prompt-templates
                     :initform nil
                     :documentation "Prompt templates for system prompt, planning, etc.")
   (instructions :initarg :instructions
                 :accessor agent-instructions
                 :initform nil
                 :type (or null string)
                 :documentation "Custom instructions inserted into the system prompt.")
   (max-steps :initarg :max-steps
              :accessor agent-max-steps
              :initform 20
              :type integer
              :documentation "Maximum number of steps before forced termination.")
   (step-number :accessor agent-step-number
                :initform 0
                :type integer
                :documentation "Current step number in the execution.")
   (planning-interval :initarg :planning-interval
                      :accessor agent-planning-interval
                      :initform nil
                      :type (or null integer)
                      :documentation "If set, run planning every N steps.")
   (state :accessor agent-state
          :initform (make-hash-table :test 'equal)
          :documentation "Agent's state dict (additional variables, images, etc.).")
   (name :initarg :name
         :accessor agent-agent-name
         :initform nil
         :type (or null string)
         :documentation "Name for this agent (required if used as managed agent).")
   (description :initarg :description
                :accessor agent-description
                :initform nil
                :type (or null string)
                :documentation "Description for this agent (required if used as managed agent).")
   (tools :accessor agent-tools
          :initform (make-hash-table :test 'equal)
          :documentation "Hash table mapping tool names to tool instances.")
   (managed-agents :accessor agent-managed-agents
                   :initform (make-hash-table :test 'equal)
                   :documentation "Hash table mapping managed agent names to agent instances.")
   (task :accessor agent-task
         :initform nil
         :type (or null string)
         :documentation "The current task being solved.")
   (memory :accessor agent-memory
           :documentation "The agent's memory (system prompt + steps).")
   (logger :initarg :logger
           :accessor agent-logger
           :documentation "The agent's logger instance.")
   (monitor :accessor agent-monitor
            :documentation "The agent's metrics monitor.")
   (step-callbacks :accessor agent-step-callbacks
                   :documentation "Registry of step callbacks.")
   (provide-run-summary :initarg :provide-run-summary
                        :accessor agent-provide-run-summary
                        :initform nil
                        :type boolean
                        :documentation "Whether to provide a run summary when used as managed agent.")
   (final-answer-checks :initarg :final-answer-checks
                        :accessor agent-final-answer-checks
                        :initform '()
                        :type list
                        :documentation "List of validation functions for the final answer.")
   (return-full-result :initarg :return-full-result
                       :accessor agent-return-full-result
                       :initform nil
                       :type boolean
                       :documentation "Whether to return RunResult or just the output.")
   (interrupt-switch :accessor agent-interrupt-switch
                     :initform nil
                     :type boolean
                     :documentation "If set to T, the agent will stop at the next step."))
  (:documentation "Abstract base class for multi-step agents using the ReAct framework.
Corresponds to Python's MultiStepAgent ABC.

The agent repeatedly:
1. Observes the current state
2. Thinks about what action to take (LLM call)
3. Executes the action (tool call or code execution)
4. Records the observation
Until final_answer is called or max_steps is reached."))

(defmethod initialize-instance :after ((agent multi-step-agent) &key
                                       (tools '())
                                       (verbosity-level smolagents/monitoring:+log-level-info+)
                                       (managed-agents nil)
                                       (step-callbacks nil)
                                       (add-base-tools nil)
                                       &allow-other-keys)
  "Initialize the agent after slot values are set.
Sets up tools, managed agents, memory, monitor, and callbacks."
  ;; Set agent name from class
  (setf (agent-name agent) (symbol-name (type-of agent)))
  ;; Set prompt templates default
  (unless (agent-prompt-templates agent)
    (setf (agent-prompt-templates agent) +empty-prompt-templates+))
  ;; Validate name
  (when (agent-agent-name agent)
    (unless (smolagents/utils:is-valid-name (agent-agent-name agent))
      (error "Agent name '~A' must be a valid identifier." (agent-agent-name agent))))
  ;; Setup logger if not provided
  (unless (slot-boundp agent 'logger)
    (setf (agent-logger agent)
          (smolagents/monitoring:make-agent-logger :level verbosity-level)))
  ;; Setup tools
  (let ((tools-ht (make-hash-table :test 'equal)))
    (dolist (tool tools)
      (setf (gethash (smolagents/tools:tool-name tool) tools-ht) tool))
    ;; Add base tools if requested
    (when add-base-tools
      (loop for (name . class-name) in smolagents/default-tools:+tool-mapping+
            do (unless (gethash name tools-ht)
                 (setf (gethash name tools-ht) (make-instance class-name)))))
    ;; Always ensure final_answer tool is present
    (unless (gethash "final_answer" tools-ht)
      (setf (gethash "final_answer" tools-ht)
            (make-instance 'smolagents/default-tools:final-answer-tool)))
    (setf (agent-tools agent) tools-ht))
  ;; Setup managed agents
  (let ((managed-ht (make-hash-table :test 'equal)))
    (when managed-agents
      (dolist (ma managed-agents)
        (let ((ma-name (agent-agent-name ma)))
          (unless (and ma-name (agent-description ma))
            (error "All managed agents need both a name and a description!"))
          (setf (gethash ma-name managed-ht) ma))))
    (setf (agent-managed-agents agent) managed-ht))
  ;; Setup memory with system prompt
  (setf (agent-memory agent)
        (smolagents/memory:make-agent-memory
         :system-prompt (initialize-system-prompt agent)))
  ;; Setup monitor
  (setf (agent-monitor agent)
        (smolagents/monitoring:make-monitor
         :tracked-model (agent-model agent)
         :logger (agent-logger agent)))
  ;; Setup step callbacks
  (setf (agent-step-callbacks agent) (smolagents/memory:make-callback-registry))
  (when step-callbacks
    (dolist (cb (if (listp step-callbacks) step-callbacks (list step-callbacks)))
      (smolagents/memory:register-callback (agent-step-callbacks agent) 'smolagents/memory:action-step cb)))
  (log:info "Initialized ~A with ~D tools and ~D managed agents"
            (agent-name agent)
            (hash-table-count (agent-tools agent))
            (hash-table-count (agent-managed-agents agent))))

;;;; ============================================================
;;;; System Prompt Generation
;;;; ============================================================

(defgeneric initialize-system-prompt (agent)
  (:documentation "Generate the system prompt for this agent.
Corresponds to Python's MultiStepAgent.initialize_system_prompt().

Subclasses should override this to customize the system prompt."))

(defmethod initialize-system-prompt ((agent multi-step-agent))
  "Default system prompt generation - uses the template with tool descriptions."
  (let* ((templates (agent-prompt-templates agent))
         (system-prompt-template (cdr (assoc :system-prompt templates)))
         ;; Build tool descriptions
         (tool-descriptions
           (with-output-to-string (s)
             (maphash (lambda (name tool)
                        (format s "- ~A: ~A~%" name (smolagents/tools:tool-description tool)))
                      (agent-tools agent))))
         ;; Build managed agent descriptions
         (managed-agent-descriptions
           (with-output-to-string (s)
             (maphash (lambda (name ma)
                        (format s "- ~A: ~A~%" name (agent-description ma)))
                      (agent-managed-agents agent)))))
    (populate-template system-prompt-template
                       `(("tools" . ,tool-descriptions)
                         ("managed_agents_descriptions" . ,managed-agent-descriptions)
                         ("instructions" . ,(or (agent-instructions agent) ""))))))

;;;; ============================================================
;;;; Agent Run
;;;; ============================================================

(defgeneric step-agent (agent action-step)
  (:documentation "Execute a single step of the agent.
Corresponds to Python's MultiStepAgent._step() / _step_stream().

Subclasses must implement this to define how the agent:
1. Calls the LLM
2. Parses the output
3. Executes tools/code
4. Records observations

Returns an action-output or NIL."))

(defun multi-step-agent-run (agent task &key (reset t) images additional-args max-steps return-full-result)
  "Run the agent for the given task.
Corresponds to Python's MultiStepAgent.run() (non-streaming mode).

TASK - the task description string
RESET - whether to reset memory (default T)
IMAGES - optional list of images
ADDITIONAL-ARGS - optional alist of extra variables
MAX-STEPS - override for max steps (default: agent's max-steps)
RETURN-FULL-RESULT - override for return-full-result setting

Returns either the final answer output or a RunResult struct."
  (let ((max-steps (or max-steps (agent-max-steps agent))))
    (log:info "Starting agent run: task=~A max-steps=~D reset=~A"
              (smolagents/utils:truncate-content task 200) max-steps reset)
    (setf (agent-task agent) task)
    (setf (agent-interrupt-switch agent) nil)
    ;; Handle additional args
    (when additional-args
      (loop for (key . value) in additional-args
            do (setf (gethash key (agent-state agent)) value))
      (setf (agent-task agent)
            (format nil "~A~%~%You have been provided with these additional arguments, ~
                        that you can access directly using the keys as variables:~%~A"
                    task additional-args)))
    ;; Update system prompt in memory
    (setf (smolagents/memory:agent-memory-system-prompt-step (agent-memory agent))
          (smolagents/memory:make-system-prompt-step
           :system-prompt (initialize-system-prompt agent)))
    ;; Reset if requested
    (when reset
      (smolagents/memory:agent-memory-reset (agent-memory agent))
      (smolagents/monitoring:monitor-reset (agent-monitor agent)))
    ;; Log the task
    (smolagents/monitoring:log-task
     (agent-logger agent)
     (string-trim '(#\Space #\Newline #\Tab) (agent-task agent))
     (format nil "~A - ~A"
             (agent-name agent)
             (if (slot-boundp (agent-model agent) 'smolagents/models::model-id)
                 (smolagents/models:model-model-id (agent-model agent))
                 ""))
     :title (agent-agent-name agent))
    ;; Add task step to memory
    (push (smolagents/memory:make-task-step :task (agent-task agent) :task-images images)
          (smolagents/memory:agent-memory-steps (agent-memory agent)))
    ;; Run the ReAct loop
    (let ((run-start-time (smolagents/monitoring:get-current-time))
          (returned-final-answer nil)
          (final-answer nil))
      (setf (agent-step-number agent) 1)
      (loop while (and (not returned-final-answer)
                       (<= (agent-step-number agent) max-steps))
            do (when (agent-interrupt-switch agent)
                 (error 'smolagents/utils:agent-error :message "Agent interrupted."))
               ;; Create action step
               (let ((action-step
                       (smolagents/memory:make-action-step
                        :step-number (agent-step-number agent)
                        :timing (smolagents/monitoring:make-timing
                                 :start-time (smolagents/monitoring:get-current-time)))))
                 (smolagents/monitoring:log-rule
                  (agent-logger agent)
                  (format nil "Step ~D" (agent-step-number agent)))
                 ;; Execute the step
                 (handler-case
                     (let ((output (step-agent agent action-step)))
                       (when (and output (typep output 'action-output) (action-output-is-final-answer output))
                         (setf final-answer (action-output-output output))
                         (log:info "Final answer received: ~A"
                                   (smolagents/utils:truncate-content (format nil "~A" final-answer) 200))
                         (smolagents/monitoring:log-info
                          (agent-logger agent)
                          "Final answer: ~A" final-answer)
                         ;; Validate final answer
                         (dolist (check (agent-final-answer-checks agent))
                           (unless (funcall check final-answer (agent-memory agent) agent)
                             (error 'smolagents/utils:agent-error
                                    :message (format nil "Final answer check ~A failed" check))))
                         (setf returned-final-answer t)
                         (setf (smolagents/memory:action-step-is-final-answer action-step) t)))
                   (smolagents/utils:agent-generation-error (e)
                     ;; Generation errors are implementation bugs - re-raise
                     (error e))
                   (smolagents/utils:agent-error (e)
                     ;; Other agent errors are model mistakes - log and continue
                     (log:warn "Agent error at step ~D: ~A" (agent-step-number agent) e)
                     (setf (smolagents/memory:action-step-error action-step) e)))
                 ;; Finalize the step
                 (setf (smolagents/monitoring:timing-end-time
                        (smolagents/memory:action-step-timing action-step))
                       (smolagents/monitoring:get-current-time))
                 (smolagents/memory:invoke-callbacks
                  (agent-step-callbacks agent) action-step :agent agent)
                 (push action-step (smolagents/memory:agent-memory-steps (agent-memory agent)))
                 (incf (agent-step-number agent))))
      ;; Handle max steps reached without final answer
      (when (and (not returned-final-answer)
                 (> (agent-step-number agent) max-steps))
        (log:warn "Agent reached max steps (~D) without final answer" max-steps)
        (setf final-answer (format nil "Max steps (~D) reached without finding a final answer." max-steps)))
      ;; Build and return result
      (let ((should-return-full
              (if return-full-result return-full-result (agent-return-full-result agent))))
        (if should-return-full
            (make-run-result
             :output final-answer
             :state (if returned-final-answer "success" "max_steps_error")
             :steps (smolagents/memory:agent-memory-get-full-steps (agent-memory agent))
             :token-usage (smolagents/monitoring:monitor-get-total-token-counts (agent-monitor agent))
             :timing (smolagents/monitoring:make-timing
                      :start-time run-start-time
                      :end-time (smolagents/monitoring:get-current-time)))
            final-answer)))))

;;;; ============================================================
;;;; ActionOutput
;;;; ============================================================
;;;; Corresponds to Python's ActionOutput dataclass.

(defstruct (action-output
            (:constructor make-action-output (&key output is-final-answer)))
  "Output from a single agent action step.
Corresponds to Python's ActionOutput dataclass."
  (output nil)
  (is-final-answer nil :type boolean))

;;;; ============================================================
;;;; ToolCallingAgent
;;;; ============================================================
;;;; Corresponds to Python's ToolCallingAgent class.
;;;; This agent uses the LLM's function calling capability.

(defclass tool-calling-agent (multi-step-agent)
  ()
  (:documentation "Agent that uses LLM function calling to interact with tools.
Corresponds to Python's ToolCallingAgent class.

This agent:
1. Sends the available tools to the LLM as function definitions
2. The LLM responds with tool calls
3. The agent executes the tool calls and returns observations
4. Repeat until final_answer is called

This is the recommended agent type when the LLM supports function calling."))

(defmethod step-agent ((agent tool-calling-agent) action-step)
  "Execute a single step of the tool-calling agent.
Calls the LLM with tools, processes tool calls, and records results."
  (log:info "ToolCallingAgent step ~D" (agent-step-number agent))
  ;; Build messages from memory
  (let* ((messages (build-messages-from-memory (agent-memory agent)))
         ;; Build tool definitions
         (tool-defs (build-tool-definitions agent))
         ;; Call the LLM
         (response (smolagents/models:model-call
                    (agent-model agent) messages
                    :tools tool-defs)))
    ;; Record model input/output
    (setf (smolagents/memory:action-step-model-input-messages action-step) messages)
    (setf (smolagents/memory:action-step-model-output-message action-step) response)
    (setf (smolagents/memory:action-step-model-output action-step)
          (smolagents/models:chat-message-content response))
    (setf (smolagents/memory:action-step-token-usage action-step)
          (smolagents/models:chat-message-token-usage response))
    ;; Process tool calls
    (let ((tool-calls (smolagents/models:chat-message-tool-calls response)))
      (when tool-calls
        (let ((tc (first tool-calls))) ; Process first tool call
          (let* ((fn (smolagents/models:chat-message-tool-call-function tc))
                 (tool-name (smolagents/models:chat-message-tool-call-function-name fn))
                 (tool-args (smolagents/models:chat-message-tool-call-function-arguments fn))
                 (call-id (smolagents/models:chat-message-tool-call-id tc)))
            (log:info "Tool call: ~A(~A) [id: ~A]" tool-name tool-args call-id)
            ;; Record tool call in memory
            (setf (smolagents/memory:action-step-tool-calls action-step)
                  (list (smolagents/memory:make-tool-call
                         :name tool-name :arguments tool-args :id call-id)))
            ;; Execute the tool
            (let ((tool (gethash tool-name (agent-tools agent))))
              (unless tool
                (error 'smolagents/utils:agent-tool-call-error
                       :message (format nil "Unknown tool: ~A" tool-name)))
              ;; Convert tool args to alist if needed
              (let* ((args-alist (if (listp tool-args) tool-args
                                     (list (cons "input" tool-args))))
                     (result (smolagents/tools:call-tool tool args-alist)))
                ;; Record observation
                (setf (smolagents/memory:action-step-observations action-step)
                      (format nil "~A" result))
                (setf (smolagents/memory:action-step-action-output action-step) result)
                ;; Check if this is a final answer
                (when (string= tool-name "final_answer")
                  (return-from step-agent
                    (make-action-output :output result :is-final-answer t)))
                (make-action-output :output result :is-final-answer nil)))))))))

;;;; ============================================================
;;;; CodeAgent
;;;; ============================================================
;;;; Corresponds to Python's CodeAgent class.
;;;; In the initial port, this is a stub/placeholder.

(defclass code-agent (multi-step-agent)
  ((additional-authorized-imports :initarg :additional-authorized-imports
                                  :accessor code-agent-additional-authorized-imports
                                  :initform '()
                                  :type list
                                  :documentation "List of additional module names the code agent can import."))
  (:documentation "Agent that generates and executes code to interact with tools.
Corresponds to Python's CodeAgent class.

NOTE: In this initial CL port, the code agent is a placeholder.
Full code execution support (with sandboxing) will be added later.
See ROADMAP.md for the planned implementation.

The Python version generates Python code snippets that call tools.
The CL version will generate Common Lisp expressions."))

(defmethod step-agent ((agent code-agent) action-step)
  "Execute a single step of the code agent.
NOTE: This is a placeholder implementation. Full code execution
will be added in a future iteration."
  (log:info "CodeAgent step ~D (placeholder implementation)" (agent-step-number agent))
  ;; Build messages from memory
  (let* ((messages (build-messages-from-memory (agent-memory agent)))
         ;; Call the LLM (no tools - code agent generates code directly)
         (response (smolagents/models:model-call
                    (agent-model agent) messages)))
    ;; Record model input/output
    (setf (smolagents/memory:action-step-model-input-messages action-step) messages)
    (setf (smolagents/memory:action-step-model-output-message action-step) response)
    (setf (smolagents/memory:action-step-model-output action-step)
          (smolagents/models:chat-message-content response))
    (setf (smolagents/memory:action-step-token-usage action-step)
          (smolagents/models:chat-message-token-usage response))
    ;; TODO: Parse code from output and execute it
    ;; For now, just record the output as an observation
    (let ((output (smolagents/models:chat-message-content response)))
      (setf (smolagents/memory:action-step-observations action-step)
            (format nil "Code execution not yet implemented in CL port. Model output: ~A" output))
      (log:warn "CodeAgent code execution not yet implemented")
      nil)))

;;;; ============================================================
;;;; Helper Functions
;;;; ============================================================

(defun build-messages-from-memory (memory)
  "Build a list of ChatMessage from the agent's memory.
Reconstructs the conversation from the system prompt and all steps."
  (let ((messages '()))
    ;; Add system prompt
    (let ((sys-messages (smolagents/memory:memory-step-to-messages
                         (smolagents/memory:agent-memory-system-prompt-step memory))))
      (setf messages (append messages sys-messages)))
    ;; Add all step messages
    (dolist (step (smolagents/memory:agent-memory-steps memory))
      (let ((step-messages (smolagents/memory:memory-step-to-messages step)))
        (setf messages (append messages step-messages))))
    (log:debug "Built ~D messages from memory" (length messages))
    messages))

(defun build-tool-definitions (agent)
  "Build tool definition alists for the LLM from the agent's tools.
Returns a list of tool definitions in the format expected by LLM APIs."
  (let ((defs '()))
    (maphash (lambda (name tool)
               (declare (ignore name))
               (push (smolagents/tools:tool-to-alist tool) defs))
             (agent-tools agent))
    (log:debug "Built ~D tool definitions" (length defs))
    defs))
