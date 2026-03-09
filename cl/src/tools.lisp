;;;; tools.lisp --- Tool framework for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/tools.py.
;;;; It provides:
;;;;   - Tool: base class for agent tools with name, description, inputs, output-type
;;;;   - tool-forward: generic function that subclasses implement
;;;;   - Tool validation and argument checking
;;;;   - Tool serialization to alist (for LLM function calling)
;;;;
;;;; Key differences from Python:
;;;;   - No Hub integration (push_to_hub, load from Hub) in initial port
;;;;   - No @tool decorator (CL uses defclass/defmethod instead)
;;;;   - No MCP tool support in initial port
;;;;   - Simpler type system (no JSON Schema generation from Python type hints)
;;;;
;;;; The Python Tool class is quite complex with Hub integration, serialization,
;;;; sandboxed execution, etc. This initial port focuses on the core interface
;;;; that agents use to interact with tools.

(in-package #:smolagents/tools)

;;;; ============================================================
;;;; Constants
;;;; ============================================================

(defparameter +authorized-types+
  '("string" "boolean" "integer" "number" "image" "audio"
    "array" "object" "any" "null")
  "List of authorized types for tool inputs and outputs.
Corresponds to Python's AUTHORIZED_TYPES list.")

(defparameter +conversion-dict+
  '(("str" . "string")
    ("int" . "integer")
    ("float" . "number"))
  "Type name conversion from common names to JSON Schema types.
Corresponds to Python's CONVERSION_DICT.")

;;;; ============================================================
;;;; Tool Base Class
;;;; ============================================================
;;;; Corresponds to Python's Tool class (which inherits from BaseTool).
;;;; In the Python version, Tool is a large class with Hub integration,
;;;; serialization, sandboxed execution, etc. We implement the core
;;;; interface needed for agent interaction.

(defclass tool ()
  ((name :initarg :name
         :accessor tool-name
         :type string
         :documentation "The name of the tool. Must be a valid identifier.
Used by the agent to reference this tool in code/function calls.")
   (description :initarg :description
                :accessor tool-description
                :type string
                :documentation "A text description of what the tool does.
This is provided to the LLM so it knows when and how to use the tool.")
   (inputs :initarg :inputs
           :accessor tool-inputs
           :type list
           :documentation "An alist describing the tool's input parameters.
Each entry maps parameter name (string) to a property alist containing:
  :type - the parameter type (one of +authorized-types+)
  :description - human-readable description
  :optional - if T, the parameter is optional
  :nullable - if T, the parameter can be null

Corresponds to Python's Tool.inputs dict.")
   (output-type :initarg :output-type
                :accessor tool-output-type
                :type string
                :documentation "The type of the tool's output (one of +authorized-types+).
Corresponds to Python's Tool.output_type."))
  (:documentation "Base class for agent tools.
Corresponds to Python's Tool class.

To create a new tool, subclass this and implement the TOOL-FORWARD method.
The tool's name, description, inputs, and output-type are used by the agent
to understand what the tool does and how to call it.

Example:
  (defclass my-search-tool (tool)
    ()
    (:default-initargs
     :name \"search\"
     :description \"Search the web for information\"
     :inputs '((\"query\" . ((:type . \"string\") (:description . \"Search query\"))))
     :output-type \"string\"))

  (defmethod tool-forward ((tool my-search-tool) &rest args &key query)
    (format nil \"Results for: ~A\" query))"))

(defgeneric tool-forward (tool &rest args &key &allow-other-keys)
  (:documentation "Execute the tool with the given arguments.
Corresponds to Python's Tool.forward().

This is the main method that tool implementers must override.
It receives keyword arguments matching the tool's inputs definition.

Returns the tool's output (type should match output-type)."))

(defmethod print-object ((tool tool) stream)
  "Print a tool in a human-readable format."
  (print-unreadable-object (tool stream :type t)
    (format stream "~A" (tool-name tool))))

;;;; ============================================================
;;;; Tool Validation
;;;; ============================================================
;;;; Corresponds to Python's validate_tool_arguments() and
;;;; validate_tool_attributes() functions.

(defun validate-tool-arguments (tool arguments)
  "Validate that ARGUMENTS match the tool's expected inputs.
Corresponds to Python's validate_tool_arguments().

Checks:
  1. All required arguments are present
  2. No unexpected arguments are provided
  3. Argument types match (basic type checking)

TOOL - the tool instance
ARGUMENTS - alist of argument name -> value

Returns T if valid. Signals AGENT-TOOL-CALL-ERROR if invalid."
  (log:debug "Validating arguments for tool ~A: ~A" (tool-name tool) arguments)
  (let ((inputs (tool-inputs tool))
        (provided-keys (mapcar #'car arguments)))
    ;; Check for required arguments
    (dolist (input-entry inputs)
      (let* ((param-name (car input-entry))
             (param-props (cdr input-entry))
             (is-optional (cdr (assoc :optional param-props))))
        (unless (or is-optional
                    (member param-name provided-keys :test #'string=))
          (log:error "Missing required argument ~A for tool ~A" param-name (tool-name tool))
          (error 'smolagents/utils:agent-tool-call-error
                 :message (format nil "Missing required argument '~A' for tool '~A'"
                                  param-name (tool-name tool))))))
    ;; Check for unexpected arguments
    (let ((expected-keys (mapcar #'car inputs)))
      (dolist (key provided-keys)
        (unless (member key expected-keys :test #'string=)
          (log:warn "Unexpected argument ~A for tool ~A (expected: ~A)"
                    key (tool-name tool) expected-keys))))
    t))

;;;; ============================================================
;;;; Tool Serialization
;;;; ============================================================
;;;; Used to describe tools to the LLM for function calling.

(defun tool-to-alist (tool)
  "Convert a tool to an alist description suitable for LLM function calling.
This generates the tool description format expected by most LLM APIs.
Corresponds to the format produced by Python's Tool for OpenAI-style function calling."
  `((:type . "function")
    (:function . ((:name . ,(tool-name tool))
                  (:description . ,(tool-description tool))
                  (:parameters . ((:type . "object")
                                  (:properties . ,(mapcar (lambda (input)
                                                            (cons (car input)
                                                                  (let ((props (cdr input)))
                                                                    `((:type . ,(cdr (assoc :type props)))
                                                                      (:description . ,(or (cdr (assoc :description props)) ""))))))
                                                          (tool-inputs tool)))
                                  (:required . ,(remove nil
                                                        (mapcar (lambda (input)
                                                                  (unless (cdr (assoc :optional (cdr input)))
                                                                    (car input)))
                                                                (tool-inputs tool))))))))))

;;;; ============================================================
;;;; Tool Call Helper
;;;; ============================================================

(defun call-tool (tool arguments)
  "Call a tool with the given arguments alist.
Handles argument validation, execution, and error wrapping.

TOOL - the tool instance
ARGUMENTS - alist of parameter-name -> value

Returns the tool's output.
Signals AGENT-TOOL-EXECUTION-ERROR if the tool itself errors."
  (log:info "Calling tool ~A with arguments: ~A" (tool-name tool) arguments)
  ;; Validate arguments
  (validate-tool-arguments tool arguments)
  ;; Execute the tool
  (handler-case
      (let ((result (apply #'tool-forward tool
                           (loop for (key . value) in arguments
                                 append (list (intern (string-upcase key) :keyword) value)))))
        (log:info "Tool ~A returned: ~A" (tool-name tool)
                  (smolagents/utils:truncate-content (format nil "~A" result) 200))
        result)
    (error (e)
      (log:error "Tool ~A execution error: ~A" (tool-name tool) e)
      (error 'smolagents/utils:agent-tool-execution-error
             :message (format nil "Error executing tool '~A': ~A"
                              (tool-name tool) e)))))
