;;;; packages.lisp --- Package definitions for smolagents-cl
;;;;
;;;; This file defines all packages used by the smolagents Common Lisp port.
;;;; It corresponds to Python's __init__.py and the various module-level exports.
;;;;
;;;; The package structure mirrors the Python module structure:
;;;;   smolagents.utils      -> smolagents/utils
;;;;   smolagents.monitoring -> smolagents/monitoring
;;;;   smolagents.models     -> smolagents/models
;;;;   smolagents.memory     -> smolagents/memory
;;;;   smolagents.tools      -> smolagents/tools
;;;;   smolagents.agents     -> smolagents/agents
;;;;
;;;; We use a single package SMOLAGENTS with internal sub-namespacing via
;;;; naming conventions, rather than multiple packages. This is the most
;;;; idiomatic Common Lisp approach and avoids excessive package management.
;;;; See docs/adr/0002-package-structure.md for the rationale.

(defpackage #:smolagents/utils
  (:use #:cl)
  (:documentation "Utility functions and error types for smolagents.
Corresponds to Python's smolagents.utils module.")
  (:export
   ;; Error types (maps to Python's AgentError hierarchy)
   #:agent-error
   #:agent-error-message
   #:agent-parsing-error
   #:agent-execution-error
   #:agent-max-steps-error
   #:agent-tool-call-error
   #:agent-tool-execution-error
   #:agent-generation-error
   ;; Utility functions
   #:make-json-serializable
   #:parse-json-blob
   #:extract-code-from-text
   #:parse-code-blobs
   #:truncate-content
   #:is-valid-name
   #:sanitize-for-rich
   ;; Constants
   #:+base-builtin-modules+
   #:+max-length-truncate-content+
   ;; Rate limiter
   #:rate-limiter
   #:make-rate-limiter
   #:throttle
   ;; Retrying
   #:retrying
   #:make-retrying
   #:call-with-retry))

(defpackage #:smolagents/monitoring
  (:use #:cl)
  (:documentation "Monitoring, logging, and telemetry for smolagents.
Corresponds to Python's smolagents.monitoring module.")
  (:export
   ;; Token usage tracking
   #:token-usage
   #:make-token-usage
   #:token-usage-input-tokens
   #:token-usage-output-tokens
   #:token-usage-total-tokens
   #:token-usage-to-alist
   ;; Timing
   #:timing
   #:make-timing
   #:timing-start-time
   #:timing-end-time
   #:timing-duration
   #:timing-to-alist
   ;; Log levels
   #:+log-level-off+
   #:+log-level-error+
   #:+log-level-info+
   #:+log-level-debug+
   ;; Agent logger
   #:agent-logger
   #:make-agent-logger
   #:agent-logger-level
   #:log-message
   #:log-error
   #:log-info
   #:log-debug
   #:log-rule
   #:log-code
   #:log-task
   #:log-markdown
   ;; Monitor
   #:monitor
   #:make-monitor
   #:monitor-reset
   #:monitor-update-metrics
   #:monitor-get-total-token-counts))

(defpackage #:smolagents/models
  (:use #:cl)
  (:documentation "LLM model interfaces and chat message types for smolagents.
Corresponds to Python's smolagents.models module.")
  (:export
   ;; Message roles (maps to Python's MessageRole enum)
   #:+role-user+
   #:+role-assistant+
   #:+role-system+
   #:+role-tool-call+
   #:+role-tool-response+
   ;; Chat message types
   #:chat-message
   #:make-chat-message
   #:chat-message-role
   #:chat-message-content
   #:chat-message-tool-calls
   #:chat-message-raw
   #:chat-message-token-usage
   #:chat-message-to-alist
   ;; Tool call types
   #:chat-message-tool-call
   #:make-chat-message-tool-call
   #:chat-message-tool-call-function
   #:make-chat-message-tool-call-function
   ;; Model base class
   #:model
   #:model-model-id
   #:model-call
   ;; Utility functions
   #:get-dict-from-nested-dataclasses
   #:remove-content-after-stop-sequences
   #:parse-json-if-needed))

(defpackage #:smolagents/memory
  (:use #:cl)
  (:documentation "Agent memory management for smolagents.
Corresponds to Python's smolagents.memory module.")
  (:export
   ;; Tool call (used in memory steps)
   #:tool-call
   #:make-tool-call
   #:tool-call-name
   #:tool-call-arguments
   #:tool-call-id
   #:tool-call-to-alist
   ;; Memory step types
   #:memory-step
   #:memory-step-to-alist
   #:memory-step-to-messages
   #:action-step
   #:make-action-step
   #:planning-step
   #:make-planning-step
   #:task-step
   #:make-task-step
   #:system-prompt-step
   #:make-system-prompt-step
   #:final-answer-step
   #:make-final-answer-step
   ;; Agent memory
   #:agent-memory
   #:make-agent-memory
   #:agent-memory-system-prompt
   #:agent-memory-steps
   #:agent-memory-reset
   #:agent-memory-get-succinct-steps
   #:agent-memory-get-full-steps
   #:agent-memory-replay
   #:agent-memory-return-full-code
   ;; Callback registry
   #:callback-registry
   #:make-callback-registry
   #:register-callback
   #:invoke-callbacks))

(defpackage #:smolagents/tools
  (:use #:cl)
  (:documentation "Tool framework for smolagents.
Corresponds to Python's smolagents.tools module.")
  (:export
   ;; Tool base class
   #:tool
   #:tool-name
   #:tool-description
   #:tool-inputs
   #:tool-output-type
   #:tool-forward
   #:tool-to-alist
   #:validate-tool-arguments
   ;; Constants
   #:+authorized-types+))

(defpackage #:smolagents/default-tools
  (:use #:cl)
  (:documentation "Built-in default tools for smolagents.
Corresponds to Python's smolagents.default_tools module.")
  (:export
   #:final-answer-tool
   #:+tool-mapping+))

(defpackage #:smolagents/agents
  (:use #:cl)
  (:documentation "Core agent logic for smolagents.
Corresponds to Python's smolagents.agents module.")
  (:export
   ;; Agent base class
   #:multi-step-agent
   #:multi-step-agent-run
   ;; Code agent
   #:code-agent
   ;; Tool calling agent
   #:tool-calling-agent
   ;; Utility
   #:populate-template))

(defpackage #:smolagents
  (:use #:cl)
  (:documentation "Main package for smolagents-cl.
Re-exports all public symbols from sub-packages.
Corresponds to Python's smolagents.__init__.")
  (:export
   ;; Version
   #:+version+))
