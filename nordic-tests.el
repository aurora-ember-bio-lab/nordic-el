;;; nordic-tests.el --- ERT tests for Nordic  -*- lexical-binding: t; -*-

;;; Code:

(require 'ert)
(require 'nordic)
(require 'nordic-vault)
(require 'nordic-api)
(require 'nordic-publish)

(defvar nordic-test-root nil)

(defun nordic-test-fake-http (_method url _payload _token)
  "Fake HTTP function for tests; returns deterministic JSON."
  (cond
   ((string-match "/api/auth/login" url)
    (list :status 200 :body "{\"token\":\"nk_test_token\"}"))
   ((string-match "/api/me/entitlements" url)
    (list :status 200 :body "{\"modules\":{\"search\":true}}"))
   ((string-match "/api/billing/checkout" url)
    (list :status 200 :body "{\"url\":\"https://checkout.example/x\"}"))
   ((string-match "/api/parser/search" url)
    (list :status 200 :body "{\"results\":[{\"doi\":\"10.1/qa\",\"title\":\"QA\"}]}"))
   ((string-match "/api/template-store/catalog" url)
    (list :status 200 :body "{\"count\":1,\"premium\":[{\"id\":\"nature-submission\",\"name\":\"Nature Submission Kit\",\"bundle\":\"publication\"}]}"))
   ((string-match "/api/template-store/.*/download" url)
    (list :status 200 :body "{\"id\":\"nature-submission\",\"name\":\"Nature Submission Kit\",\"body\":\"* Abstract\\n\",\"charged\":true}"))
   ((string-match "/api/parser/fulltext" url)
    (list :status 200 :body "{\"title\":\"QA Paper\",\"format\":\"jats\",\"sections\":[{\"title\":\"Methods\",\"text\":\"QA method\"}],\"counts\":{\"tables\":2,\"formulas\":1,\"references\":5}}"))
   ((string-match "/api/jobs" url)
    (list :status 200 :body "{\"job_id\":\"job-42\"}"))
   (t
    (list :status 200 :body "{}"))))

(define-derived-mode nordic-test-mode fundamental-mode "NordicTest")

(ert-deftest nordic-test-project-creation ()
  (let ((nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-study" "QA Study")
    (should (file-exists-p (expand-file-name "manifest.json"
                                             (nordic-vault-project-dir "qa-study"))))
    (should (file-exists-p (expand-file-name "notes/index.org"
                                             (nordic-vault-project-dir "qa-study"))))
    (should (file-exists-p (expand-file-name "library.bib"
                                             (nordic-vault-project-dir "qa-study"))))
    (should (equal "QA Study"
                   (gethash "title" (nordic-vault-read-manifest "qa-study"))))
    (should (member "qa-study" (nordic-vault-projects)))))

(ert-deftest nordic-test-templates-and-links ()
  (let ((nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-links" "Links")
    (let ((path (nordic-vault-new-note "qa-links" "methods" "protocol")))
      (with-temp-file path
        (insert "* Protocol\nSee [[literature]] and [[QA Study]].\n"))
      (should (file-exists-p path))
      (should (assoc "literature" (nordic-vault-wikilinks "qa-links")))
      (should (member path (nordic-vault-backlinks "qa-links" "literature")))
      (should (= 1 (length (nordic-vault-search-notes "qa-links" "Protocol")))))))

(ert-deftest nordic-test-cache-and-source ()
  (let ((nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-cache" "Cache")
    (nordic-vault-capture-source "qa-cache" "10.1000/qa")
    (should (file-exists-p
             (expand-file-name "sources/10.1000_qa.meta.json"
                               (nordic-vault-project-dir "qa-cache"))))
    (let ((data (make-hash-table :test 'equal)))
      (puthash "title" "Cached article" data)
      (nordic-vault-cache-put "10.1000/qa" data)
      (should (equal "Cached article"
                     (gethash "title" (nordic-vault-cache-get "10.1000/qa")))))))

(ert-deftest nordic-test-review-stripping ()
  (let ((text (concat "* Results\nReal result.\n"
                      "#+BEGIN_NORDIC_REVIEW\nPI comment\n"
                      "#+END_NORDIC_REVIEW\n* Discussion\n")))
    (let ((cleaned (nordic-vault-strip-reviews text)))
      (should (string-match-p "Real result" cleaned))
      (should-not (string-match-p "PI comment" cleaned)))))

(ert-deftest nordic-test-package-excludes-reviews ()
  (let ((nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-publish" "Publish")
    (nordic-vault--write-file
     (expand-file-name "draft/manuscript.org"
                       (nordic-vault-project-dir "qa-publish"))
     (concat "* Draft\nVisible.\n#+BEGIN_NORDIC_REVIEW\nSecret PI note\n"
             "#+END_NORDIC_REVIEW\n"))
    (let ((payload (nordic-vault-package "qa-publish" "tex")))
      (should (equal "tex" (gethash "format" payload)))
      (should (string-match-p "Visible" (gethash "draft" payload)))
      (should-not (string-match-p "Secret PI note" (gethash "draft" payload))))))

(ert-deftest nordic-test-api-with-fake-http ()
  (let ((nordic-api-request-function #'nordic-test-fake-http)
        (nordic-api-token "fake-token")
        (nordic-api-base "https://example.invalid"))
    (let ((login (nordic-api-login "a@b.co" "pw")))
      (should (= 200 (plist-get login :status)))
      (should (equal "nk_test_token" nordic-api-token)))
    (let ((ent (nordic-api-entitlements)))
      (should (hash-table-p (gethash "modules" (plist-get ent :data)))))
    (let ((checkout (nordic-api-checkout "search")))
      (should (string-match-p "checkout.example"
                              (gethash "url" (plist-get checkout :data)))))))

(ert-deftest nordic-test-template-catalog ()
  (let ((nordic-template-catalog-file "/tmp/nordic-el-test/templates/core.json")
        (nordic-university-presets-file "/tmp/nordic-el-test/presets/universities.json")
        (nordic--template-cache nil)
        (nordic-vault-root nordic-test-root))
    (should (= 20 (length (nordic--template-entries "free"))))
    (should (= 200 (length (nordic--template-entries "locked"))))
    (should (= 16 (length (gethash "languages" (nordic--template-catalog)))))
    (should (= 5 (length (gethash "presets" (nordic-university-presets)))))
    (should (= 25 (length (nordic-templates-with-latin))))
    (nordic-vault-create-project "tpl" "Templates")
    (nordic-template-new "Clinical Case Report")
    (let ((content (nordic-vault--read-file
                    (expand-file-name "notes/med-clinical-case-report.org"
                                      (nordic-vault-project-dir "tpl")))))
      (should (string-match-p "\\[INSERT" content))
      (should (string-match-p "Purpose" content)))))

(ert-deftest nordic-test-template-import ()
  (let ((nordic-api-request-function #'nordic-test-fake-http)
        (nordic-api-token "fake-token")
        (nordic-api-base "https://example.invalid")
        (nordic-vault-root nordic-test-root))
    (let ((catalog (nordic-api-template-catalog)))
      (should (= 200 (plist-get catalog :status)))
      (should (= 1 (length (gethash "premium" (plist-get catalog :data))))))
    (nordic-vault-create-project "imp" "Import")
    (nordic-template-import "nature-submission")
    (let ((content (nordic-vault--read-file
                    (expand-file-name "notes/nature-submission.org"
                                      (nordic-vault-project-dir "imp")))))
      (should (string-match-p "Abstract" content)))))

(ert-deftest nordic-test-fulltext-api ()
  (let ((nordic-api-request-function #'nordic-test-fake-http)
        (nordic-api-token "fake-token")
        (nordic-api-base "https://example.invalid"))
    (let ((response (nordic-api-fulltext '(("pmcid" . "PMC123")))))
      (should (= 200 (plist-get response :status)))
      (should (equal "QA Paper" (gethash "title" (plist-get response :data))))
      (should (= 2 (gethash "tables" (gethash "counts" (plist-get response :data))))))))

(ert-deftest nordic-test-confidential-blocks-publish ()
  (let ((nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-secret" "Secret")
    (let ((manifest (nordic-vault-read-manifest "qa-secret")))
      (puthash "confidential" t manifest)
      (nordic-vault-save-manifest "qa-secret" manifest))
    (should (nordic-publish-confidential-p "qa-secret"))
    (should-error (nordic-publish "qa-secret" "tex" t))))

(ert-deftest nordic-test-job-submission ()
  (let ((nordic-api-request-function #'nordic-test-fake-http)
        (nordic-api-token "fake-token")
        (nordic-vault-root nordic-test-root))
    (nordic-vault-create-project "qa-job" "Job")
    (let* ((payload (nordic-vault-package "qa-job" "docx"))
           (response (nordic-api-job-submit payload))
           (job-id (gethash "job_id" (plist-get response :data))))
      (should (equal "job-42" job-id))
      (nordic-publish--store-job "qa-job" job-id)
      (should (equal "job-42"
                     (gethash "job_id" (nordic-vault-read-manifest "qa-job")))))))

(defun nordic-tests-run ()
  "Run all Nordic ERT tests (for batch mode)."
  (let ((nordic-test-root (make-temp-file "nordic-test-" t)))
    (unwind-protect
        (ert-run-tests-batch-and-exit t)
      (delete-directory nordic-test-root t))))

(provide 'nordic-tests)
;;; nordic-tests.el ends here
