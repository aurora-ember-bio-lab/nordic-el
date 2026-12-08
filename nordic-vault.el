;;; nordic-vault.el --- Local research vault for Nordic  -*- lexical-binding: t; -*-

;; Author: Aurora Ember Cyber Bio Lab
;; Version: 0.1
;; Package-Requires: ((emacs "28.1"))
;; Keywords: notes, research, org

;;; Commentary:

;; Local-first storage for a researcher's study.  Everything lives under
;; `nordic-vault-root'; no network access is performed here.

;;; Code:

(require 'json)
(require 'seq)
(require 'org nil t)

(defgroup nordic-vault nil
  "Local Nordic research vault."
  :group 'nordic)

(defcustom nordic-vault-root (expand-file-name "~/nordic")
  "Root directory of the local Nordic vault."
  :type 'directory
  :group 'nordic-vault)

(defconst nordic-note-templates
  '(("imrad" . "* Introduction\n* Methods\n* Results\n* Discussion\n")
    ("protocol" . "* Objective\n* Materials\n* Procedure\n* Observations\n")
    ("literature" . "| Source | Claim | Evidence | Notes |\n|---|---|---|---|\n")
    ("grant" . "* Summary\n* Objectives\n* Work plan\n* Budget\n"))
  "Alist of note template name to initial Org content.")

(defvar nordic-current-project nil
  "Slug of the study project used by interactive commands.")

(defun nordic-vault-projects-dir ()
  "Return the directory holding study projects."
  (expand-file-name "projects" nordic-vault-root))

(defun nordic-vault-cache-dir ()
  "Return the directory holding parsed-article cache."
  (expand-file-name "cache/parsed" nordic-vault-root))

(defun nordic-vault-project-dir (slug)
  "Return the directory for project SLUG."
  (expand-file-name slug (nordic-vault-projects-dir)))

(defun nordic-vault--ensure-dir (dir)
  "Create DIR including parents when missing."
  (unless (file-directory-p dir)
    (make-directory dir t))
  dir)

(defun nordic-vault--write-file (path content)
  "Write CONTENT to PATH, creating parent directories."
  (nordic-vault--ensure-dir (file-name-directory path))
  (with-temp-file path
    (insert content))
  path)

(defun nordic-vault--read-file (path)
  "Return the contents of PATH, or nil when absent."
  (when (file-exists-p path)
    (with-temp-buffer
      (insert-file-contents path)
      (buffer-string))))

(defun nordic-vault-manifest-path (slug)
  "Return the manifest path of project SLUG."
  (expand-file-name "manifest.json" (nordic-vault-project-dir slug)))

(defun nordic-vault-read-manifest (slug)
  "Return the manifest of SLUG as a hash table, or nil."
  (let ((raw (nordic-vault--read-file (nordic-vault-manifest-path slug))))
    (when raw
      (condition-case nil
          (json-parse-string raw :object-type 'hash-table :array-type 'list)
        (error nil)))))

(defun nordic-vault-save-manifest (slug manifest)
  "Write MANIFEST (a hash table) for project SLUG."
  (let ((alist (mapcar (lambda (key)
                         (cons key (gethash key manifest)))
                       (hash-table-keys manifest))))
    (nordic-vault--write-file (nordic-vault-manifest-path slug)
                              (json-encode alist))))

(defun nordic-vault-projects ()
  "Return a list of slugs for projects that have a manifest."
  (let ((dir (nordic-vault-projects-dir)))
    (if (file-directory-p dir)
        (seq-filter (lambda (entry)
                      (file-exists-p (nordic-vault-manifest-path entry)))
                    (directory-files dir nil "^[^.]"))
      nil)))

(defun nordic-vault-create-project (slug title)
  "Create a new study project SLUG with TITLE and return its directory."
  (unless (string-match-p "\\`[a-zA-Z0-9][a-zA-Z0-9_-]*\\'" slug)
    (error "Invalid project slug: %s" slug))
  (let* ((dir (nordic-vault-project-dir slug))
         (manifest (make-hash-table :test 'equal)))
    (when (file-exists-p (nordic-vault-manifest-path slug))
      (error "Project already exists: %s" slug))
    (dolist (sub '("notes" "sources" "figures" "draft" "reviews"))
      (nordic-vault--ensure-dir (expand-file-name sub dir)))
    (puthash "id" slug manifest)
    (puthash "title" title manifest)
    (puthash "created_at" (format-time-string "%Y-%m-%dT%H:%M:%SZ" (current-time) t) manifest)
    (puthash "template" "imrad" manifest)
    (puthash "confidential" json-false manifest)
    (puthash "org_id" "" manifest)
    (nordic-vault-save-manifest slug manifest)
    (nordic-vault--write-file
     (expand-file-name "notes/index.org" dir)
     (concat "#+TITLE: " title "\n\n" (cdr (assoc "imrad" nordic-note-templates))))
    (nordic-vault--write-file (expand-file-name "library.bib" dir) "")
    (nordic-vault--write-file
     (expand-file-name "draft/manuscript.org" dir)
     (concat "#+TITLE: " title "\n\n* Abstract\n* Introduction\n"))
    (setq nordic-current-project slug)
    dir))

(defun nordic-vault-new-note (project name template)
  "Create NOTE NAME in PROJECT from TEMPLATE and return its path."
  (let* ((content (cdr (assoc template nordic-note-templates)))
         (path (expand-file-name (format "notes/%s.org" name)
                                 (nordic-vault-project-dir project))))
    (unless content
      (error "Unknown template: %s" template))
    (nordic-vault--write-file path (concat "#+TITLE: " name "\n\n" content))
    path))

(defun nordic-vault-org-files (project)
  "Return all Org files of PROJECT."
  (directory-files-recursively (nordic-vault-project-dir project) "\\.org\\'"))

(defun nordic-vault-search-notes (project query)
  "Return (FILE . LINE) pairs in PROJECT matching QUERY."
  (let (hits)
    (dolist (file (nordic-vault-org-files project))
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (while (search-forward-regexp (regexp-quote query) nil t)
          (push (cons file (line-number-at-pos)) hits))))
    (nreverse hits)))

(defun nordic-vault-wikilinks (project)
  "Return an alist of link target to list of files for PROJECT."
  (let (result)
    (dolist (file (nordic-vault-org-files project))
      (with-temp-buffer
        (insert-file-contents file)
        (goto-char (point-min))
        (while (re-search-forward "\\[\\[\\([^]]+\\)\\]\\]" nil t)
          (let* ((target (match-string-no-properties 1))
                 (cell (assoc target result)))
            (if cell
                (setcdr cell (delete-dups (cons file (cdr cell))))
              (push (cons target (list file)) result))))))
    (nreverse result)))

(defun nordic-vault-backlinks (project target)
  "Return files in PROJECT linking to TARGET."
  (cdr (assoc target (nordic-vault-wikilinks project))))

(defun nordic-vault-cache-key (identifier)
  "Return a filesystem-safe cache key for IDENTIFIER."
  (let ((key (downcase (string-trim (or identifier "")))))
    (when (string-empty-p key)
      (error "Empty cache key"))
    (replace-regexp-in-string "[^a-z0-9._-]+" "_" key)))

(defun nordic-vault-cache-get (identifier)
  "Return cached parsed data for IDENTIFIER, or nil."
  (let* ((raw (nordic-vault--read-file
               (expand-file-name (concat (nordic-vault-cache-key identifier) ".json")
                                 (nordic-vault-cache-dir)))))
    (when raw
      (condition-case nil
          (json-parse-string raw :object-type 'hash-table :array-type 'list)
        (error nil)))))

(defun nordic-vault-cache-put (identifier data)
  "Store DATA in the local cache under IDENTIFIER."
  (nordic-vault--write-file
   (expand-file-name (concat (nordic-vault-cache-key identifier) ".json")
                     (nordic-vault-cache-dir))
   (json-encode (mapcar (lambda (key) (cons key (gethash key data)))
                        (hash-table-keys data)))))

(defun nordic-vault-capture-source (project identifier)
  "Create a local source stub for DOI/arXiv IDENTIFIER in PROJECT."
  (let* ((key (nordic-vault-cache-key identifier))
         (meta (make-hash-table :test 'equal))
         (dir (nordic-vault-project-dir project)))
    (puthash "identifier" identifier meta)
    (puthash "bibtex" (format "@article{%s,\n  title = {[INSERT TITLE]},\n  author = {[INSERT AUTHORS]},\n  year = {[INSERT YEAR]}\n}\n" key) meta)
    (nordic-vault--write-file
     (expand-file-name (format "sources/%s.meta.json" key) dir)
     (json-encode (mapcar (lambda (k) (cons k (gethash k meta)))
                          (hash-table-keys meta))))
    meta))

(defun nordic-vault-strip-reviews (text)
  "Remove nordic review blocks from TEXT before publication."
  (with-temp-buffer
    (insert text)
    (goto-char (point-min))
    (while (re-search-forward "#\\+BEGIN_NORDIC_REVIEW.*\n\\(?:.\\|\n\\)*?#\\+END_NORDIC_REVIEW.*\n?" nil t)
      (replace-match ""))
    (buffer-string)))

(defun nordic-vault-package (project format)
  "Return a JSON-ready hash table payload for publishing PROJECT in FORMAT."
  (let* ((dir (nordic-vault-project-dir project))
         (manifest (or (nordic-vault-read-manifest project)
                       (error "Unknown project: %s" project)))
         (draft (nordic-vault--read-file (expand-file-name "draft/manuscript.org" dir)))
         (bib (nordic-vault--read-file (expand-file-name "library.bib" dir)))
         (payload (make-hash-table :test 'equal)))
    (puthash "type" "publish" payload)
    (puthash "format" format payload)
    (puthash "project_id" (gethash "id" manifest) payload)
    (puthash "title" (or (gethash "title" manifest) project) payload)
    (puthash "draft" (nordic-vault-strip-reviews (or draft "")) payload)
    (puthash "bibtex" (or bib "") payload)
    (puthash "figures" (directory-files (expand-file-name "figures" dir) nil
                                        "\\.\\(png\\|jpg\\|jpeg\\|pdf\\|svg\\)\\'")
             payload)
    payload))

(provide 'nordic-vault)
;;; nordic-vault.el ends here
