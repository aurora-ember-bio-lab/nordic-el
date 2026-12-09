;;; nordic-api.el --- HTTP client for nordiclab.app  -*- lexical-binding: t; -*-

;; Author: Aurora Ember Cyber Bio Lab
;; Version: 0.1
;; Package-Requires: ((emacs "28.1"))

;;; Commentary:

;; Thin API layer.  All HTTP goes through `nordic-api-request-function' so
;; tests can replace it with a fake without touching the real service.

;;; Code:

(require 'json)
(require 'url)
(require 'auth-source)

(defvar url-http-attempt-keepalives t
  "Dynamic variable from url.el, declared here for byte compilation.")

(defgroup nordic-api nil
  "NordicLab API connection."
  :group 'nordic)

(defcustom nordic-api-base "https://www.nordiclab.app"
  "Base URL of the NordicLab backend."
  :type 'string
  :group 'nordic-api)

(defvar nordic-api-token nil
  "Personal access token used when `auth-source' has none.")

(defvar nordic-api-request-function #'nordic-api--http
  "Function used for raw HTTP requests.  Override in tests.")

(defun nordic-api--token ()
  "Return the Nordic personal access token, or nil."
  (if nordic-api-token
      nordic-api-token
    (let* ((found (nth 0 (auth-source-search :host "nordiclab.app"
                                             :user "nordic"
                                             :max 1)))
           (secret (plist-get found :secret)))
      (when (functionp secret) (setq secret (funcall secret)))
      (when (stringp secret) secret))))

(defun nordic-api--http (method url payload token)
  "Perform METHOD against URL with JSON PAYLOAD and TOKEN.
Return a plist (:status STATUS :body STRING)."
  (let* ((url-request-method method)
         (url-request-extra-headers
          (append (list (cons "Content-Type" "application/json"))
                  (when token (list (cons "Authorization" (concat "Bearer " token))))))
         (url-request-data (when payload (json-encode payload)))
         (url-http-attempt-keepalives nil)
         (buffer (condition-case nil
                     (url-retrieve-synchronously url nil nil 30)
                   (error nil))))
    (if (not buffer)
        (list :status 0 :body "")
      (prog1
          (with-current-buffer buffer
            (goto-char (point-min))
            (let ((status-line (buffer-substring-no-properties
                                (line-beginning-position) (line-end-position)))
                  status)
              (if (string-match "HTTP/[0-9.]+\\s-+\\([0-9]+\\)" status-line)
                  (setq status (string-to-number (match-string 1 status-line)))
                (setq status 0))
              (if (search-forward "\n\n" nil t)
                  (list :status status
                        :body (buffer-substring-no-properties (point) (point-max)))
                (list :status status :body ""))))
        (kill-buffer buffer)))))

(defun nordic-api-request (method path &optional payload token)
  "Call METHOD PATH on the backend with optional JSON PAYLOAD and TOKEN.
Return a plist (:status STATUS :data PARSED :raw BODY).  PARSED is a
hash table when the response is JSON, otherwise nil."
  (let* ((url (concat (string-trim-right nordic-api-base "/") path))
         (response (funcall nordic-api-request-function
                            method url payload (or token (nordic-api--token))))
         (status (plist-get response :status))
         (raw (or (plist-get response :body) ""))
         (parsed (condition-case nil
                     (json-parse-string raw :object-type 'hash-table
                                        :array-type 'list :null-object nil)
                   (error nil))))
    (list :status status :data parsed :raw raw)))

(defun nordic-api--field (data key)
  "Return field KEY from hash table DATA, or nil."
  (when (hash-table-p data) (gethash key data)))

(defun nordic-api-login (email password)
  "Log in with EMAIL and PASSWORD; store token in `nordic-api-token'."
  (let ((response (nordic-api-request
                   "POST" "/api/auth/login"
                   (list (cons "email" email) (cons "password" password)))))
    (when (= 200 (plist-get response :status))
      (setq nordic-api-token (nordic-api--field (plist-get response :data) "token")))
    response))

(defun nordic-api-device-start ()
  "Start the device-code flow; return the response plist."
  (nordic-api-request "POST" "/api/auth/device/start"
                      (list (cons "scopes" "search publish team"))))

(defun nordic-api-device-token (device-code)
  "Exchange DEVICE-CODE for a token."
  (let ((response (nordic-api-request "POST" "/api/auth/device/token"
                                      (list (cons "device_code" device-code)))))
    (when (= 200 (plist-get response :status))
      (setq nordic-api-token (nordic-api--field (plist-get response :data) "token")))
    response))

(defun nordic-api-me ()
  "Return the signed-in user record."
  (nordic-api-request "GET" "/api/auth/me"))

(defun nordic-api-entitlements ()
  "Return module entitlements for the current user."
  (nordic-api-request "GET" "/api/me/entitlements"))

(defun nordic-api-checkout (module &optional org-id seats)
  "Request a Stripe Checkout URL for MODULE, ORG-ID and SEATS."
  (nordic-api-request
   "POST" "/api/billing/checkout"
   (list (cons "module" module)
         (when org-id (cons "org_id" org-id))
         (when seats (cons "seats" seats)))))

(defun nordic-api-search (query &optional sources limit)
  "Search the server parser for QUERY using SOURCES and LIMIT."
  (nordic-api-request
   "POST" "/api/parser/search"
   (list (cons "q" query)
         (cons "sources" (or sources '("arxiv" "crossref" "semanticscholar")))
         (cons "limit" (or limit 10)))))

(defun nordic-api-template-catalog ()
  "Fetch the premium template catalog from nordiclab.app."
  (nordic-api-request "GET" "/api/template-store/catalog"))

(defun nordic-api-template-download (id)
  "Download premium template ID; charges one credit on first import."
  (nordic-api-request "GET" (format "/api/template-store/%s/download" id)))

(defun nordic-api-fulltext (payload)
  "Fetch structured full text for PAYLOAD (pmcid, arxiv_id or doi)."
  (nordic-api-request "POST" "/api/parser/fulltext" payload))

(defun nordic-api-job-submit (payload)
  "Submit a publish JOB payload and return the response."
  (nordic-api-request "POST" "/api/jobs" payload))

(defun nordic-api-job-status (job-id)
  "Return the status of JOB-ID."
  (nordic-api-request "GET" (format "/api/jobs/%s" job-id)))

(defun nordic-api-job-download-url (job-id)
  "Return the download URL for JOB-ID."
  (format "%s/api/jobs/%s/download"
          (string-trim-right nordic-api-base "/") job-id))

(provide 'nordic-api)
;;; nordic-api.el ends here
