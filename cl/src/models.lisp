;;;; models.lisp --- LLM model interfaces and chat message types
;;;;
;;;; This file corresponds to Python's smolagents/models.py.
;;;; It provides:
;;;;   - MessageRole: enum for message roles (user, assistant, system, etc.)
;;;;   - ChatMessage: structured message type for LLM conversations
;;;;   - ChatMessageToolCall: tool call representation within messages
;;;;   - Model: abstract base class for LLM model interfaces
;;;;   - Utility functions for message handling
;;;;
;;;; Key differences from Python:
;;;;   - No support for streaming (ChatMessageStreamDelta) in initial port
;;;;   - No provider-specific implementations (OpenAI, Anthropic, etc.) yet
;;;;   - Model is a protocol/generic function interface instead of ABC
;;;;   - Uses defstruct instead of @dataclass
;;;;
;;;; Provider-specific model implementations will be added later.
;;;; See ROADMAP.md for the planned implementation order.

(in-package #:smolagents/models)

;;;; ============================================================
;;;; Message Roles
;;;; ============================================================
;;;; Corresponds to Python's MessageRole(str, Enum).
;;;; We use keyword constants instead of an enum class.

(defconstant +role-user+ "user"
  "User role in conversation. Corresponds to MessageRole.USER.")
(defconstant +role-assistant+ "assistant"
  "Assistant/LLM role in conversation. Corresponds to MessageRole.ASSISTANT.")
(defconstant +role-system+ "system"
  "System prompt role. Corresponds to MessageRole.SYSTEM.")
(defconstant +role-tool-call+ "tool-call"
  "Tool call role (assistant requesting tool use). Corresponds to MessageRole.TOOL_CALL.")
(defconstant +role-tool-response+ "tool-response"
  "Tool response role (result from tool execution). Corresponds to MessageRole.TOOL_RESPONSE.")

(defun valid-role-p (role)
  "Check if ROLE is a valid message role string."
  (member role (list +role-user+ +role-assistant+ +role-system+
                     +role-tool-call+ +role-tool-response+)
          :test #'string=))

;;;; ============================================================
;;;; Tool Call Types
;;;; ============================================================
;;;; Corresponds to Python's ChatMessageToolCallFunction and ChatMessageToolCall.

(defstruct (chat-message-tool-call-function
            (:constructor make-chat-message-tool-call-function
                (&key name arguments description)))
  "Function details within a tool call.
Corresponds to Python's ChatMessageToolCallFunction dataclass.

NAME - name of the function/tool to call
ARGUMENTS - arguments for the function (typically an alist)
DESCRIPTION - optional description of what the function does"
  (name "" :type string)
  (arguments nil)
  (description nil :type (or null string)))

(defstruct (chat-message-tool-call
            (:constructor make-chat-message-tool-call
                (&key function id type)))
  "A tool call within a chat message.
Corresponds to Python's ChatMessageToolCall dataclass.

FUNCTION - the function details (name, arguments, description)
ID - unique identifier for this tool call
TYPE - type of call (typically \"function\")"
  (function nil :type (or null chat-message-tool-call-function))
  (id "" :type string)
  (type "function" :type string))

(defmethod print-object ((tc chat-message-tool-call) stream)
  "Print a tool call in a human-readable format.
Corresponds to Python's ChatMessageToolCall.__str__()."
  (format stream "Call: ~A: Calling ~A with arguments: ~A"
          (chat-message-tool-call-id tc)
          (chat-message-tool-call-function-name (chat-message-tool-call-function tc))
          (chat-message-tool-call-function-arguments (chat-message-tool-call-function tc))))

;;;; ============================================================
;;;; Chat Message
;;;; ============================================================
;;;; Corresponds to Python's ChatMessage dataclass.

(defstruct (chat-message
            (:constructor %make-chat-message))
  "A message in a chat conversation with an LLM.
Corresponds to Python's ChatMessage dataclass.

ROLE - the role of the message sender (user, assistant, system, tool-call, tool-response)
CONTENT - the message content (string or list of content parts with type/text/image)
TOOL-CALLS - list of tool calls if this is an assistant message requesting tools
RAW - the raw API response object (for debugging/inspection)
TOKEN-USAGE - token usage information for this message"
  (role +role-user+ :type string)
  (content nil :type (or null string list))
  (tool-calls nil :type list)
  (raw nil)
  (token-usage nil :type (or null smolagents/monitoring:token-usage)))

(defun make-chat-message (&key (role +role-user+) content tool-calls raw token-usage)
  "Create a ChatMessage, coercing tool calls if needed.
Corresponds to Python's ChatMessage.__init__ + __post_init__."
  (log:debug "Creating chat-message with role=~A" role)
  (%make-chat-message :role role
                      :content content
                      :tool-calls tool-calls
                      :raw raw
                      :token-usage token-usage))

(defun chat-message-to-alist (msg &key (include-raw nil))
  "Convert a chat message to an alist for serialization.
Corresponds to Python's ChatMessage.model_dump_json() (via get_dict_from_nested_dataclasses).

INCLUDE-RAW - if NIL (default), omits the raw field from serialization"
  (let ((result `((:role . ,(chat-message-role msg))
                  (:content . ,(chat-message-content msg)))))
    (when (chat-message-tool-calls msg)
      (push (cons :tool-calls
                  (mapcar (lambda (tc)
                            `((:id . ,(chat-message-tool-call-id tc))
                              (:type . ,(chat-message-tool-call-type tc))
                              (:function . ((:name . ,(chat-message-tool-call-function-name
                                                       (chat-message-tool-call-function tc)))
                                            (:arguments . ,(chat-message-tool-call-function-arguments
                                                            (chat-message-tool-call-function tc)))))))
                          (chat-message-tool-calls msg)))
            result))
    (when (and include-raw (chat-message-raw msg))
      (push (cons :raw (chat-message-raw msg)) result))
    result))

(defun chat-message-from-alist (data &key raw token-usage)
  "Create a ChatMessage from an alist.
Corresponds to Python's ChatMessage.from_dict().

DATA - alist with :role, :content, and optionally :tool-calls
RAW - optional raw API response
TOKEN-USAGE - optional token usage information"
  (let ((tool-calls-data (cdr (assoc :tool-calls data))))
    (make-chat-message
     :role (cdr (assoc :role data))
     :content (cdr (assoc :content data))
     :tool-calls (when tool-calls-data
                   (mapcar (lambda (tc)
                             (let ((fn-data (cdr (assoc :function tc))))
                               (make-chat-message-tool-call
                                :function (make-chat-message-tool-call-function
                                           :name (cdr (assoc :name fn-data))
                                           :arguments (cdr (assoc :arguments fn-data)))
                                :id (cdr (assoc :id tc))
                                :type (cdr (assoc :type tc)))))
                           tool-calls-data))
     :raw raw
     :token-usage token-usage)))

;;;; ============================================================
;;;; Utility Functions
;;;; ============================================================

(defun get-dict-from-nested-dataclasses (obj &key ignore-key)
  "Recursively convert nested structs to alists.
Corresponds to Python's get_dict_from_nested_dataclasses().

In CL, this handles chat-message and related structs."
  (cond
    ((chat-message-p obj)
     (let ((result (chat-message-to-alist obj)))
       (when ignore-key
         (setf result (remove ignore-key result :key #'car)))
       result))
    ((chat-message-tool-call-p obj)
     `((:id . ,(chat-message-tool-call-id obj))
       (:type . ,(chat-message-tool-call-type obj))
       (:function . ,(let ((fn (chat-message-tool-call-function obj)))
                       `((:name . ,(chat-message-tool-call-function-name fn))
                         (:arguments . ,(chat-message-tool-call-function-arguments fn)))))))
    (t obj)))

(defun remove-content-after-stop-sequences (content stop-sequences)
  "Remove content after any stop sequence is encountered.
Some providers may return NIL content (e.g., when responding purely with tool calls),
so we skip processing in that case.

Corresponds to Python's remove_content_after_stop_sequences()."
  (if (or (null content) (null stop-sequences))
      content
      (progn
        (log:debug "Checking ~D stop sequences" (length stop-sequences))
        (dolist (stop-seq stop-sequences)
          (let ((pos (search stop-seq content)))
            (when pos
              (log:debug "Found stop sequence ~S at position ~D" stop-seq pos)
              (setf content (subseq content 0 pos)))))
        content)))

(defun parse-json-if-needed (value)
  "Parse VALUE as JSON if it's a string that looks like JSON, otherwise return as-is.
Corresponds to Python's parse_json_if_needed()."
  (if (and (stringp value)
           (plusp (length value))
           (or (char= (char value 0) #\{)
               (char= (char value 0) #\[)))
      (handler-case
          (cl-json:decode-json-from-string value)
        (error ()
          (log:debug "Failed to parse as JSON, returning as string: ~A"
                     (smolagents/utils:truncate-content value 100))
          value))
      value))

;;;; ============================================================
;;;; Model Base Class (Protocol)
;;;; ============================================================
;;;; Corresponds to Python's Model ABC.
;;;; In CL, we use a CLOS class with generic functions instead of ABC.

(defclass model ()
  ((model-id :initarg :model-id
             :accessor model-model-id
             :type string
             :documentation "Identifier string for the model (e.g., 'gpt-4', 'claude-3').")
   (rate-limiter :initarg :rate-limiter
                 :accessor model-rate-limiter
                 :initform nil
                 :documentation "Optional rate limiter for API calls."))
  (:documentation "Abstract base class for LLM model interfaces.
Corresponds to Python's Model ABC.

Subclasses must implement the MODEL-CALL generic function.
Each subclass represents a specific LLM provider (OpenAI, Anthropic, etc.)

See ROADMAP.md for planned provider implementations."))

(defgeneric model-call (model messages &key tools tool-choice stop-sequences max-tokens response-format)
  (:documentation "Call the LLM model with the given messages and return a ChatMessage.
Corresponds to Python's Model.__call__().

MESSAGES - list of ChatMessage instances forming the conversation
TOOLS - optional list of tool definitions the model can use
TOOL-CHOICE - optional tool choice strategy ('auto', 'none', or specific tool)
STOP-SEQUENCES - optional list of strings that stop generation
MAX-TOKENS - optional maximum tokens to generate
RESPONSE-FORMAT - optional format specification for structured output

Returns a ChatMessage with the model's response."))

;;;; ============================================================
;;;; Constants for structured code agent response
;;;; ============================================================
;;;; Corresponds to Python's CODEAGENT_RESPONSE_FORMAT.

(defparameter +codeagent-response-format+
  '((:type . "json_schema")
    (:json-schema . ((:schema . ((:additional-properties . :false)
                                 (:properties . ((:thought . ((:description . "A free form text description of the thought process.")
                                                              (:title . "Thought")
                                                              (:type . "string")))
                                                 (:code . ((:description . "Valid code snippet implementing the thought.")
                                                           (:title . "Code")
                                                           (:type . "string")))))
                                 (:required . ("thought" "code"))
                                 (:title . "ThoughtAndCodeAnswer")
                                 (:type . "object")))
                     (:name . "ThoughtAndCodeAnswer")
                     (:strict . t))))
  "JSON schema response format for code agents.
Corresponds to Python's CODEAGENT_RESPONSE_FORMAT constant.")
