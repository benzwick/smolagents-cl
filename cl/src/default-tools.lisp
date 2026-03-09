;;;; default-tools.lisp --- Built-in default tools for smolagents
;;;;
;;;; This file corresponds to Python's smolagents/default_tools.py.
;;;; It provides:
;;;;   - FinalAnswerTool: the mandatory tool that returns the final answer
;;;;   - +tool-mapping+: mapping of default tool names to classes
;;;;
;;;; Key differences from Python:
;;;;   - No DuckDuckGoSearchTool (requires web search API)
;;;;   - No VisitWebpageTool (requires web browsing)
;;;;   - No UserInputTool (requires interactive input)
;;;;   - Only FinalAnswerTool is implemented initially
;;;;
;;;; Additional tools will be added incrementally. See ROADMAP.md.

(in-package #:smolagents/default-tools)

;;;; ============================================================
;;;; FinalAnswerTool
;;;; ============================================================
;;;; Corresponds to Python's FinalAnswerTool class.
;;;; This is the most critical tool - it's how the agent returns its result.

(defclass final-answer-tool (smolagents/tools:tool)
  ()
  (:default-initargs
   :name "final_answer"
   :description "Provides a final answer to the given problem."
   :inputs '(("answer" . ((:type . "any")
                           (:description . "The final answer to the problem"))))
   :output-type "any")
  (:documentation "Tool that the agent uses to return its final answer.
Corresponds to Python's FinalAnswerTool class.

This tool is special: when the agent calls final_answer(), the agent loop
terminates and returns the provided answer. Every agent has this tool
automatically added to its toolbox.

The tool simply passes through whatever answer is given."))

(defmethod smolagents/tools:tool-forward ((tool final-answer-tool) &rest args &key answer)
  "Return the answer as-is. The agent framework handles the termination logic.
Corresponds to Python's FinalAnswerTool.forward()."
  (declare (ignore args))
  (log:info "FinalAnswerTool called with answer: ~A"
            (smolagents/utils:truncate-content (format nil "~A" answer) 200))
  answer)

;;;; ============================================================
;;;; Tool Mapping
;;;; ============================================================
;;;; Corresponds to Python's TOOL_MAPPING dict.

(defparameter +tool-mapping+
  `(("final_answer" . final-answer-tool))
  "Mapping of default tool names to their class symbols.
Corresponds to Python's TOOL_MAPPING.

In the initial CL port, only final_answer is available.
Additional tools (search, web browse, etc.) will be added later.
See ROADMAP.md for the planned implementation order.")
