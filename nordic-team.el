;;; nordic-team.el --- Git-backed team sync for Nordic  -*- lexical-binding: t; -*-

;; Author: Aurora Ember Cyber Bio Lab
;; Version: 0.1
;; Package-Requires: ((emacs "28.1"))

;;; Commentary:

;; Team collaboration stays in Git.  All conflicts are surfaced by standard
;; Emacs tools (Magit / ediff / smerge); no proprietary editor is required.

;;; Code:

(require 'nordic-vault)
(require 'nordic-api)

(defvar nordic-team-org-id nil
  "Organisation identifier used by team commands.")

(defun nordic-team--git (project &rest args)
  "Run git in PROJECT with ARGS."
  (let* ((dir (nordic-vault-project-dir project))
         (default-directory dir)
         (result (apply #'process-file "git" nil nil nil args)))
    (if (zerop result)
        t
      (message "Nordic: git %s failed in %s" (mapconcat #'identity args " ") dir)
      nil)))

(defun nordic-team-init (project)
  "Initialise a Git repository for PROJECT when absent."
  (let ((dir (nordic-vault-project-dir project)))
    (unless (file-directory-p (expand-file-name ".git" dir))
      (nordic-team--git project "init"))
    (message "Nordic: repository ready at %s" dir)))

(defun nordic-team-sync (project)
  "Rebase local changes and push PROJECT to its team remote."
  (nordic-team-init project)
  (and (nordic-team--git project "pull" "--rebase")
       (nordic-team--git project "push")
       (progn (message "Nordic: team sync complete") t)))

(defun nordic-team-open (project)
  "Open PROJECT in Magit when available, otherwise in Dired."
  (if (fboundp 'magit-status)
      (let ((default-directory (nordic-vault-project-dir project)))
        (magit-status default-directory))
    (find-file (nordic-vault-project-dir project))))

(defun nordic-review-note (project text)
  "Append a PI review note TEXT to PROJECT's review file."
  (let* ((path (expand-file-name "reviews/notes.org"
                                 (nordic-vault-project-dir project)))
         (block (format "\n#+BEGIN_NORDIC_REVIEW\n[%s] %s\n%s\n#+END_NORDIC_REVIEW\n"
                        (format-time-string "%Y-%m-%d %H:%M" (current-time))
                        (user-full-name) text)))
    (nordic-vault--write-file path
                              (concat (or (nordic-vault--read-file path) "") block))
    path))

(defun nordic-team-library (org-id)
  "Fetch the shared literature pool of ORG-ID into the current project."
  (let ((response (nordic-api-request
                   "GET" (format "/api/orgs/%s/library" org-id))))
    (if (= 200 (plist-get response :status))
        (progn
          (setq nordic-team-org-id org-id)
          (message "Nordic: shared library fetched"))
      (message "Nordic: library request failed (HTTP %s)"
               (plist-get response :status)))))

(provide 'nordic-team)
;;; nordic-team.el ends here
