;;; nordic-publish.el --- Publication jobs for Nordic  -*- lexical-binding: t; -*-

;; Author: Aurora Ember Cyber Bio Lab
;; Version: 0.1
;; Package-Requires: ((emacs "28.1"))

;;; Commentary:

;; Package a local study and submit it as an asynchronous job.  Polling uses
;; `run-at-time' so Emacs is never blocked.

;;; Code:

(require 'nordic-vault)
(require 'nordic-api)

(defconst nordic-publish-poll-seconds 5
  "Interval between job status checks.")

(defvar nordic-publish-timers (make-hash-table :test 'equal)
  "Map of project slug to active polling timer.")

(defun nordic-publish--manifest (project)
  "Return the manifest of PROJECT or signal an error."
  (or (nordic-vault-read-manifest project)
      (error "Unknown project: %s" project)))

(defun nordic-publish-confidential-p (project)
  "Return non-nil when PROJECT is marked confidential."
  (let ((flag (gethash "confidential" (nordic-publish--manifest project))))
    (and flag (not (eq flag json-false)))))

(defun nordic-publish-estimate ()
  "Return the estimated credit cost of one publication job."
  1)

(defun nordic-publish--store-job (project job-id)
  "Store JOB-ID in the manifest of PROJECT."
  (let ((manifest (nordic-publish--manifest project)))
    (puthash "job_id" job-id manifest)
    (puthash "job_status" "queued" manifest)
    (nordic-vault-save-manifest project manifest)))

(defun nordic-publish--set-status (project status)
  "Store STATUS in the manifest of PROJECT."
  (let ((manifest (nordic-publish--manifest project)))
    (puthash "job_status" status manifest)
    (nordic-vault-save-manifest project manifest)))

(defun nordic-publish--download (job-id path)
  "Download the result of JOB-ID to PATH."
  (let* ((url (nordic-api-job-download-url job-id))
         (response (funcall nordic-api-request-function
                            "GET" url nil (nordic-api--token)))
         (body (plist-get response :body)))
    (when (and body (= 200 (plist-get response :status)))
      (nordic-vault--write-file path body)
      path)))

(defun nordic-publish--poll (project job-id)
  "Poll JOB-ID for PROJECT and download the file when done."
  (let* ((response (nordic-api-job-status job-id))
         (status (plist-get response :status))
         (data (plist-get response :data))
         (job-status (and data (gethash "status" data))))
    (cond
     ((not (= status 200))
      (nordic-publish--set-status project (format "error-%s" status))
      (remhash project nordic-publish-timers)
      (message "Nordic: job %s failed with HTTP %s" job-id status))
     ((member job-status '("done" "succeeded" "complete"))
      (nordic-publish--set-status project "done")
      (remhash project nordic-publish-timers)
      (let ((path (expand-file-name
                   (format "draft/result-%s.out" job-id)
                   (nordic-vault-project-dir project))))
        (when (nordic-publish--download job-id path)
          (message "Nordic: publication ready at %s" path))))
     ((equal job-status "failed")
      (nordic-publish--set-status project "failed")
      (remhash project nordic-publish-timers)
      (message "Nordic: job %s failed" job-id))
     (t
      (nordic-publish--set-status project (or job-status "queued"))
      (puthash project
               (run-at-time nordic-publish-poll-seconds nil
                            #'nordic-publish--poll project job-id)
               nordic-publish-timers)))))

(defun nordic-publish (project &optional format no-confirm)
  "Publish PROJECT as FORMAT (default \"tex\").
With NO-CONFIRM non-nil, skip the credit confirmation prompt."
  (interactive (list (or nordic-current-project
                         (read-string "Project slug: "))
                     (completing-read "Format (tex/docx/pptx): "
                                      '("tex" "docx" "pptx") nil t nil nil "tex")))
  (when (nordic-publish-confidential-p project)
    (user-error "Project is confidential; publication to cloud is blocked"))
  (unless (nordic-api--token)
    (user-error "No Nordic API token; run M-x nordic-login"))
  (unless format (setq format "tex"))
  (unless (or no-confirm
              (y-or-n-p (format "Spend about %s credit(s) to publish? "
                                (nordic-publish-estimate))))
    (user-error "Publication cancelled"))
  (let* ((payload (nordic-vault-package project format))
         (response (nordic-api-job-submit payload))
         (data (plist-get response :data))
         (job-id (and data (gethash "job_id" data))))
    (if job-id
        (progn
          (nordic-publish--store-job project job-id)
          (puthash project
                   (run-at-time 1 nil #'nordic-publish--poll project job-id)
                   nordic-publish-timers)
          (message "Nordic: job %s queued" job-id))
      (message "Nordic: job submission failed (HTTP %s)"
               (plist-get response :status)))))

(defun nordic-publish-cancel (project)
  "Cancel background polling for PROJECT."
  (let ((timer (gethash project nordic-publish-timers)))
    (when timer (cancel-timer timer))
    (remhash project nordic-publish-timers)
    (nordic-publish--set-status project "cancelled")
    (message "Nordic: polling cancelled for %s" project)))

(provide 'nordic-publish)
;;; nordic-publish.el ends here
