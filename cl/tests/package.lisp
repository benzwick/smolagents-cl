;;;; package.lisp --- Test package definition for smolagents-cl
;;;;
;;;; Defines the test package and the top-level test suite.
;;;; Uses FiveAM as the testing framework (CL equivalent of pytest).

(defpackage #:smolagents-tests
  (:use #:cl #:fiveam)
  (:documentation "Test suite for smolagents-cl.
Uses FiveAM testing framework.")
  (:export #:run-all-tests))

(in-package #:smolagents-tests)

;; Define the top-level test suite
(def-suite smolagents-tests
  :description "All tests for smolagents-cl")

(defun run-all-tests ()
  "Run all smolagents tests and return results.
This is called by the ASDF test-op."
  (run! 'smolagents-tests))
