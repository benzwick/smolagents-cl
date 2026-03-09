;;;; test-agents.lisp --- Tests for the agents module
;;;;
;;;; Tests correspond to Python's tests/test_agents.py.
;;;; Uses FiveAM testing framework.
;;;;
;;;; Note: Full agent integration tests require a mock model.
;;;; These tests focus on the structural components.

(in-package #:smolagents-tests)

(def-suite agents-tests
  :description "Tests for smolagents/agents module"
  :in smolagents-tests)

(in-suite agents-tests)

;;;; ============================================================
;;;; Prompt Template Tests
;;;; ============================================================

(test prompt-templates-creation
  "Test prompt templates creation."
  (let ((templates (smolagents/agents:make-prompt-templates
                    :system-prompt "You are an agent.")))
    (is (string= "You are an agent." (cdr (assoc :system-prompt templates))))
    (is (assoc :planning templates))
    (is (assoc :managed-agent templates))
    (is (assoc :final-answer templates))))

(test empty-prompt-templates
  "Test empty prompt templates have all required keys."
  (let ((templates smolagents/agents:+empty-prompt-templates+))
    (is (assoc :system-prompt templates))
    (is (assoc :planning templates))
    (is (assoc :managed-agent templates))
    (is (assoc :final-answer templates))))

;;;; ============================================================
;;;; RunResult Tests
;;;; ============================================================

(test run-result-creation
  "Test RunResult creation."
  (let ((result (smolagents/agents:make-run-result
                 :output "42"
                 :state "success"
                 :steps '()
                 :timing (smolagents/monitoring:make-timing :start-time 1.0 :end-time 2.0))))
    (is (string= "42" (smolagents/agents:run-result-output result)))
    (is (string= "success" (smolagents/agents:run-result-state result)))
    (is (null (smolagents/agents:run-result-steps result)))))

(test run-result-to-alist
  "Test RunResult serialization."
  (let* ((result (smolagents/agents:make-run-result
                  :output "42"
                  :state "success"
                  :steps '()
                  :timing (smolagents/monitoring:make-timing :start-time 1.0 :end-time 2.0)))
         (alist (smolagents/agents:run-result-to-alist result)))
    (is (string= "42" (cdr (assoc :output alist))))
    (is (string= "success" (cdr (assoc :state alist))))))

;;;; ============================================================
;;;; Template Rendering Tests
;;;; ============================================================

(test populate-template-basic
  "Test basic template variable substitution."
  (let ((result (smolagents/agents:populate-template
                 "Hello {{name}}, you have {{count}} items."
                 '(("name" . "Alice") ("count" . "3")))))
    (is (string= "Hello Alice, you have 3 items." result))))

(test populate-template-no-variables
  "Test template with no variables to substitute."
  (let ((result (smolagents/agents:populate-template
                 "No variables here."
                 '())))
    (is (string= "No variables here." result))))

;;;; ============================================================
;;;; ActionOutput Tests
;;;; ============================================================

(test action-output-creation
  "Test ActionOutput creation."
  (let ((output (smolagents/agents:make-action-output
                 :output "result"
                 :is-final-answer t)))
    (is (string= "result" (smolagents/agents:action-output-output output)))
    (is (smolagents/agents:action-output-is-final-answer output))))

(test action-output-not-final
  "Test ActionOutput that is not a final answer."
  (let ((output (smolagents/agents:make-action-output
                 :output "intermediate"
                 :is-final-answer nil)))
    (is (not (smolagents/agents:action-output-is-final-answer output)))))
