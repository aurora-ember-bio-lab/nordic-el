;;; nordic.el --- Local-first research notebook for scientists  -*- lexical-binding: t; -*-

;; Author: Aurora Ember Cyber Bio Lab
;; Version: 0.1
;; Package-Requires: ((emacs "28.1"))
;; Keywords: notes, research, org, local-first

;;; Commentary:

;; Nordic is a free, local Org-mode notebook for researchers.  Notes, sources,
;; BibTeX and drafts live in ~/nordic.  Paid server modules (search, publish,
;; team) are opt-in and cost-visible.  See README.md.

;;; Code:

(require 'nordic-vault)
(require 'nordic-api)
(require 'nordic-publish)
(require 'nordic-team)

(defgroup nordic nil
  "Local-first research notebook."
  :group 'applications)

(defvar nordic-prefix-map
  (make-sparse-keymap)
  "Prefix keymap for Nordic commands.")

(defcustom nordic-template-catalog-file nil
  "Path to templates/core.json.  When nil, look next to nordic.el."
  :type '(choice (const :tag "Auto" nil) file)
  :group 'nordic)

(defcustom nordic-university-presets-file nil
  "Path to presets/universities.json.  When nil, look next to nordic.el."
  :type '(choice (const :tag "Auto" nil) file)
  :group 'nordic)

(defvar nordic--template-cache nil)

(defun nordic--template-catalog ()
  "Return the template catalog as a hash table."
  (or nordic--template-cache
      (let* ((file (or nordic-template-catalog-file
                       (let ((lib (locate-library "nordic")))
                         (and lib (expand-file-name "templates/core.json"
                                                    (file-name-directory lib))))))
             (raw (and file (file-exists-p file)
                       (with-temp-buffer (insert-file-contents file) (buffer-string)))))
        (unless raw (error "Nordic template catalog not found: %s" file))
        (setq nordic--template-cache
              (json-parse-string raw :object-type 'hash-table :array-type 'list)))))

(defun nordic--template-entries (key)
  "Return template entries under KEY from the catalog."
  (or (gethash key (nordic--template-catalog)) nil))

(defun nordic-university-presets ()
  "Return the university formatting presets as a hash table."
  (let* ((file (or nordic-university-presets-file
                   (let ((lib (locate-library "nordic")))
                     (and lib (expand-file-name "presets/universities.json"
                                                (file-name-directory lib))))))
         (raw (and file (file-exists-p file)
                   (with-temp-buffer (insert-file-contents file) (buffer-string)))))
    (when raw
      (json-parse-string raw :object-type 'hash-table :array-type 'list))))

(defun nordic-templates-with-latin ()
  "Return free and locked templates that support Latin terminology."
  (let (result)
    (dolist (key '("free" "locked"))
      (dolist (entry (nordic--template-entries key))
        (let ((flag (gethash "latin_support" entry)))
          (when (and flag (not (memq flag '(:false :json-false))))
            (push (cons key entry) result)))))
    (nreverse result)))

(defun nordic-latin-template-list ()
  "Show Latin-aware templates and their tier."
  (interactive)
  (let ((lines (mapcar (lambda (pair)
                         (format "[%s] %s"
                                 (if (string= (car pair) "free") "FREE" "LOCKED")
                                 (gethash "name" (cdr pair))))
                       (nordic-templates-with-latin))))
    (if (not lines)
        (message "Nordic: no Latin-aware templates")
      (with-current-buffer (get-buffer-create "*Nordic Latin templates*")
        (erase-buffer)
        (insert (mapconcat #'identity lines "\n"))
        (goto-char (point-min))
        (display-buffer (current-buffer))))))

(defun nordic-university-preset-list ()
  "Show available university formatting presets."
  (interactive)
  (let* ((presets (nordic-university-presets))
         (items (or (and presets (gethash "presets" presets)) nil))
         (lines (mapcar (lambda (p) (format "%s — %s" (gethash "id" p) (gethash "name" p))) items)))
    (if (not lines)
        (message "Nordic: no university presets found")
      (with-current-buffer (get-buffer-create "*Nordic university presets*")
        (erase-buffer)
        (insert (mapconcat #'identity lines "\n"))
        (goto-char (point-min))
        (display-buffer (current-buffer))))))

(defun nordic-template-catalog ()
  "List premium templates available from nordiclab.app."
  (interactive)
  (let* ((response (nordic-api-template-catalog))
         (data (plist-get response :data))
         (items (or (and data (gethash "premium" data)) nil))
         (lines (mapcar (lambda (t)
                          (format "[PREMIUM] %s — %s (%s)"
                                  (gethash "id" t) (gethash "name" t)
                                  (or (gethash "bundle" t) "pro")))
                        items)))
    (if (not lines)
        (message "Nordic: template catalog unavailable (HTTP %s)"
                 (plist-get response :status))
      (with-current-buffer (get-buffer-create "*Nordic template catalog*")
        (erase-buffer)
        (insert (mapconcat #'identity lines "\n"))
        (goto-char (point-min))
        (display-buffer (current-buffer))))))

(defun nordic-template-import (id)
  "Import purchased template ID into the current study as an Org note."
  (interactive (list (completing-read "Template id: "
                                      '("nature-submission" "science-submission" "mit-thesis")
                                      nil t)))
  (let* ((response (nordic-api-template-download id))
         (data (plist-get response :data)))
    (if (or (not (= 200 (plist-get response :status))) (not data))
        (message "Nordic: import failed (HTTP %s)" (plist-get response :status))
      (let* ((project (nordic--project))
             (path (expand-file-name (format "notes/%s.org"
                                             (nordic-vault-cache-key id))
                                     (nordic-vault-project-dir project))))
        (nordic-vault--write-file path (or (gethash "body" data) ""))
        (find-file path)
        (message "Nordic: imported %s%s" id
                 (if (gethash "charged" data) " (1 credit)" " (already owned)"))))))

(defun nordic-template-new (name)
  "Create a note from the free template NAME in the current project."
  (interactive (list (completing-read "Template: "
                                     (mapcar (lambda (t) (gethash "name" t))
                                             (nordic--template-entries "free"))
                                     nil t)))
  (let* ((entry (seq-find (lambda (t) (string= (gethash "name" t) name))
                          (nordic--template-entries "free")))
         (slug (and entry (nordic-vault-cache-key (gethash "id" entry))))
         (project (nordic--project))
         (path (expand-file-name (format "notes/%s.org" slug)
                                 (nordic-vault-project-dir project))))
    (unless entry (user-error "Unknown template: %s" name))
    (nordic-vault--write-file path (or (gethash "body" entry) ""))
    (find-file path)
    (message "Nordic: created %s" path)))

(defun nordic-premium-templates ()
  "List locked premium templates and their modules."
  (interactive)
  (let ((lines (mapcar (lambda (t)
                         (format "[LOCKED:%s] %s" (or (gethash "bundle" t) "pro")
                                 (gethash "name" t)))
                       (nordic--template-entries "locked"))))
    (with-current-buffer (get-buffer-create "*Nordic premium templates*")
      (erase-buffer)
      (insert (mapconcat #'identity lines "\n"))
      (goto-char (point-min))
      (display-buffer (current-buffer)))))

(defvar nordic-mode-map
  (let ((map (make-sparse-keymap)))
    (define-prefix-command 'nordic-prefix-map)
    (define-key map (kbd "C-c n") 'nordic-prefix-map)
    map)
  "Keymap for `nordic-mode'.")

(define-key nordic-prefix-map "c" #'nordic-create-project)
(define-key nordic-prefix-map "o" #'nordic-open-project)
(define-key nordic-prefix-map "n" #'nordic-new-note)
(define-key nordic-prefix-map "s" #'nordic-search-notes)
(define-key nordic-prefix-map "f" #'nordic-parse-search)
(define-key nordic-prefix-map "F" #'nordic-parse-fulltext)
(define-key nordic-prefix-map "l" #'nordic-login)
(define-key nordic-prefix-map "b" #'nordic-billing)
(define-key nordic-prefix-map "p" #'nordic-publish-current)
(define-key nordic-prefix-map "t" #'nordic-team-sync-current)
(define-key nordic-prefix-map "r" #'nordic-review-note-current)
(define-key nordic-prefix-map "T" #'nordic-template-new)
(define-key nordic-prefix-map "P" #'nordic-premium-templates)
(define-key nordic-prefix-map "U" #'nordic-university-preset-list)
(define-key nordic-prefix-map "L" #'nordic-latin-template-list)
(define-key nordic-prefix-map "C" #'nordic-template-catalog)
(define-key nordic-prefix-map "I" #'nordic-template-import)

;;;###autoload
(define-minor-mode nordic-mode
  "Minor mode providing the Nordic notebook commands under C-c n."
  :global t
  :lighter " Nordic")

(defun nordic--project ()
  "Return the current project slug or prompt for one."
  (or nordic-current-project
      (setq nordic-current-project (read-string "Project slug: "))))

(defun nordic-create-project (slug title)
  "Create a new study project SLUG with TITLE."
  (interactive "sProject slug: \nsTitle: ")
  (nordic-vault-create-project slug title)
  (message "Nordic: project %s created" slug))

(defun nordic-open-project (slug)
  "Open the index note of project SLUG."
  (interactive (list (completing-read "Project: " (nordic-vault-projects))))
  (setq nordic-current-project slug)
  (find-file (expand-file-name "notes/index.org"
                               (nordic-vault-project-dir slug))))

(defun nordic-new-note (name template)
  "Create a note NAME from TEMPLATE in the current project."
  (interactive (list (read-string "Note name: ")
                     (completing-read "Template: "
                                      (mapcar #'car nordic-note-templates)
                                      nil t nil nil "imrad")))
  (find-file (nordic-vault-new-note (nordic--project) name template)))

(defun nordic-search-notes (query)
  "Search local notes of the current project for QUERY."
  (interactive "sSearch local notes: ")
  (let ((hits (nordic-vault-search-notes (nordic--project) query)))
    (with-current-buffer (get-buffer-create "*Nordic search*")
      (erase-buffer)
      (dolist (hit hits)
        (insert (format "%s:%s\n" (car hit) (cdr hit))))
      (goto-char (point-min))
      (display-buffer (current-buffer)))))

(defun nordic-parse-search (query)
  "Run a paid parser search for QUERY, using the local cache first."
  (interactive "sSearch literature: ")
  (let ((response (nordic-api-search query)))
    (if (/= 200 (plist-get response :status))
        (message "Nordic: search failed (HTTP %s)"
                 (plist-get response :status))
      (let* ((data (plist-get response :data))
             (results (or (and data (gethash "results" data)) nil)))
        (dolist (item (or results nil))
          (let ((id (or (gethash "doi" item) (gethash "arxiv_id" item)
                        (gethash "id" item))))
            (when id (nordic-vault-capture-source (nordic--project) id))
            (when (and id item)
              (nordic-vault-cache-put id item))))
        (message "Nordic: %s result(s), cached locally"
                 (length (or results nil)))))))

(defun nordic-parse-fulltext (identifier)
  "Fetch full text for PMCID, DOI or arXiv ID and save an Org note."
  (interactive "sPMCID, DOI or arXiv ID: ")
  (let* ((payload (cond ((string-match-p "^PMC[0-9]+$" identifier)
                         (list (cons "pmcid" identifier)))
                        ((string-match-p "^10\\." identifier)
                         (list (cons "doi" identifier)))
                        (t (list (cons "arxiv_id" identifier)))))
         (response (nordic-api-fulltext payload))
         (data (plist-get response :data)))
    (if (or (not (= 200 (plist-get response :status))) (not data))
        (message "Nordic: full-text lookup failed (HTTP %s)"
                 (plist-get response :status))
      (let* ((project (nordic--project))
             (key (nordic-vault-cache-key identifier))
             (path (expand-file-name (format "notes/fulltext-%s.org" key)
                                     (nordic-vault-project-dir project))))
        (with-temp-file path
          (insert (format "#+TITLE: %s\n" (or (gethash "title" data) identifier)))
          (insert (format "#+NORDIC_SOURCE: %s\n#+NORDIC_FORMAT: %s\n\n"
                          identifier (or (gethash "format" data) "")))
          (dolist (section (or (gethash "sections" data) nil))
            (insert (format "* %s\n%s\n\n" (or (gethash "title" section) "Section")
                            (or (gethash "text" section) ""))))
          (insert "* Provenance\n")
          (let ((counts (gethash "counts" data)))
            (insert (format "- source: %s\n- url: %s\n- tables: %s\n- formulas: %s\n- references: %s\n"
                            identifier
                            (or (gethash "fulltext_url" data) (gethash "source_url" data) "")
                            (or (and counts (gethash "tables" counts)) 0)
                            (or (and counts (gethash "formulas" counts)) 0)
                            (or (and counts (gethash "references" counts)) 0)))))
        (find-file path)
        (message "Nordic: full-text note saved")))))

(defun nordic-login (email password)
  "Log in to nordiclab.app with EMAIL and PASSWORD."
  (interactive "sEmail: \nP password: ")
  (let ((response (nordic-api-login email password)))
    (if (= 200 (plist-get response :status))
        (message "Nordic: signed in")
      (message "Nordic: login failed (HTTP %s)"
               (plist-get response :status)))))

(defun nordic-billing (pack-id)
  "Open a Stripe Checkout page for article PACK-ID (20/50/100 articles)."
  (interactive (list (completing-read "Article pack: "
                                      '("articles-20" "articles-50" "articles-100")
                                      nil t nil nil "articles-20")))
  (let ((response (nordic-api-request "POST" "/api/create-topup-session"
                                      (list (cons "packId" pack-id)))))
    (let ((url (and (plist-get response :data)
                    (gethash "url" (plist-get response :data)))))
      (if url
          (progn (browse-url url)
                 (message "Nordic: checkout opened for %s" pack-id))
        (message "Nordic: checkout failed (HTTP %s)"
                 (plist-get response :status))))))

(defun nordic-publish-current (format)
  "Publish the current project in FORMAT."
  (interactive (list (completing-read "Format: " '("tex" "docx" "pptx")
                                      nil t nil nil "tex")))
  (nordic-publish (nordic--project) format))

(defun nordic-team-sync-current ()
  "Git-sync the current project."
  (interactive)
  (nordic-team-sync (nordic--project)))

(defun nordic-review-note-current (text)
  "Add a PI review note TEXT to the current project."
  (interactive "sReview note: ")
  (nordic-review-note (nordic--project) text))

(provide 'nordic)
;;; nordic.el ends here
