;; MigraNet Document Verification Contract
;; Manages document attestation, verification, and compliance tracking

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u2001))
(define-constant ERR-DOCUMENT-NOT-FOUND (err u2002))
(define-constant ERR-INVALID-DOCUMENT-TYPE (err u2003))
(define-constant ERR-DOCUMENT-EXPIRED (err u2004))
(define-constant ERR-ALREADY-VERIFIED (err u2005))
(define-constant ERR-INSUFFICIENT-SIGNATURES (err u2006))
(define-constant ERR-AUTHORITY-NOT-FOUND (err u2007))
(define-constant ERR-INVALID-SIGNATURE (err u2008))
(define-constant ERR-DOCUMENT-REVOKED (err u2009))
(define-constant ERR-INVALID-ATTESTATION (err u2010))
(define-constant ERR-FRAUD-DETECTED (err u2011))

;; Contract deployer (Document Authority)
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Document type constants
(define-constant DOC-TYPE-PASSPORT u1)
(define-constant DOC-TYPE-NATIONAL-ID u2)
(define-constant DOC-TYPE-BIRTH-CERTIFICATE u3)
(define-constant DOC-TYPE-MARRIAGE-CERTIFICATE u4)
(define-constant DOC-TYPE-EDUCATION-DIPLOMA u5)
(define-constant DOC-TYPE-EMPLOYMENT-CONTRACT u6)
(define-constant DOC-TYPE-BANK-STATEMENT u7)
(define-constant DOC-TYPE-MEDICAL-CERTIFICATE u8)
(define-constant DOC-TYPE-CRIMINAL-RECORD u9)
(define-constant DOC-TYPE-TRAVEL-ITINERARY u10)

;; Verification status constants
(define-constant VERIFICATION-STATUS-PENDING u0)
(define-constant VERIFICATION-STATUS-VERIFIED u1)
(define-constant VERIFICATION-STATUS-REJECTED u2)
(define-constant VERIFICATION-STATUS-EXPIRED u3)
(define-constant VERIFICATION-STATUS-REVOKED u4)

;; Authority type constants
(define-constant AUTHORITY-TYPE-GOVERNMENT u1)
(define-constant AUTHORITY-TYPE-EDUCATIONAL u2)
(define-constant AUTHORITY-TYPE-MEDICAL u3)
(define-constant AUTHORITY-TYPE-FINANCIAL u4)
(define-constant AUTHORITY-TYPE-LEGAL u5)

;; System parameters
(define-data-var document-counter uint u0)
(define-data-var attestation-counter uint u0)
(define-data-var authority-counter uint u0)
(define-data-var verification-fee uint u100000) ;; 0.1 STX verification fee
(define-data-var min-signatures-required uint u2) ;; Minimum signatures for verification
(define-data-var fraud-detection-enabled bool true)

;; Data structures
(define-map documents (buff 32) {
  document-id: uint,
  document-type: uint,
  owner: principal,
  issuing-authority: principal,
  issued-at: uint,
  expires-at: (optional uint),
  verification-status: uint,
  document-metadata: (string-utf8 500),
  signatures: (list 5 principal),
  attestations: (list 10 uint),
  fraud-flags: uint
})

(define-map attestations uint {
  attestation-id: uint,
  document-hash: (buff 32),
  attestor: principal,
  attestation-type: uint,
  attestation-data: (string-utf8 1000),
  created-at: uint,
  signature-hash: (buff 32),
  verified: bool
})

(define-map authorities principal {
  authority-id: uint,
  authority-type: uint,
  authority-name: (string-utf8 200),
  jurisdiction: (string-utf8 100),
  public-key: (buff 33),
  authorized-document-types: (list 20 uint),
  active: bool,
  created-at: uint,
  total-attestations: uint
})

(define-map verification-requests uint {
  requester: principal,
  document-hash: (buff 32),
  requested-at: uint,
  verification-type: uint,
  status: uint,
  verifiers: (list 5 principal),
  verification-result: (optional bool),
  completed-at: (optional uint)
})

(define-map document-relationships (buff 32) (list 10 (buff 32))) ;; Related documents
(define-map authority-permissions principal (list 20 uint)) ;; Permitted document types
(define-map fraud-reports uint {
  reporter: principal,
  document-hash: (buff 32),
  fraud-type: (string-utf8 200),
  evidence: (string-utf8 1000),
  reported-at: uint,
  investigated: bool
})

(define-map compliance-certificates uint {
  certificate-id: uint,
  holder: principal,
  certificate-type: uint,
  issued-by: principal,
  valid-from: uint,
  valid-until: uint,
  compliance-data: (string-utf8 500)
})

;; Read-only functions
(define-read-only (get-document (document-hash (buff 32)))
  (map-get? documents document-hash)
)

(define-read-only (get-attestation (attestation-id uint))
  (map-get? attestations attestation-id)
)

(define-read-only (get-authority (authority principal))
  (map-get? authorities authority)
)

(define-read-only (get-verification-request (request-id uint))
  (map-get? verification-requests request-id)
)

(define-read-only (get-compliance-certificate (certificate-id uint))
  (map-get? compliance-certificates certificate-id)
)

(define-read-only (get-document-relationships (document-hash (buff 32)))
  (default-to (list) (map-get? document-relationships document-hash))
)

(define-read-only (is-authorized-authority (authority principal) (document-type uint))
  (match (map-get? authorities authority)
    auth-data 
      (and (get active auth-data)
           (is-some (index-of (get authorized-document-types auth-data) document-type)))
    false
  )
)

(define-read-only (get-fraud-report (report-id uint))
  (map-get? fraud-reports report-id)
)

(define-read-only (calculate-verification-confidence (document-hash (buff 32)))
  (match (map-get? documents document-hash)
    doc-data 
      (let (
        (signature-count (len (get signatures doc-data)))
        (attestation-count (len (get attestations doc-data)))
        (fraud-flags (get fraud-flags doc-data))
      )
        (if (> fraud-flags u0)
          u0 ;; Zero confidence if fraud detected
          (+ (* signature-count u25) (* attestation-count u10)) ;; Max 100% confidence
        )
      )
    u0
  )
)

(define-read-only (get-system-statistics)
  {
    total-documents: (var-get document-counter),
    total-attestations: (var-get attestation-counter),
    total-authorities: (var-get authority-counter),
    verification-fee: (var-get verification-fee),
    fraud-detection: (var-get fraud-detection-enabled)
  }
)

;; Private functions
(define-private (is-valid-document-type (doc-type uint))
  (and (>= doc-type DOC-TYPE-PASSPORT) (<= doc-type DOC-TYPE-TRAVEL-ITINERARY))
)

(define-private (is-document-expired (document-hash (buff 32)))
  (match (map-get? documents document-hash)
    doc-data 
      (match (get expires-at doc-data)
        expiry-date (> stacks-block-height expiry-date)
        false
      )
    true
  )
)

(define-private (add-signature-to-document (document-hash (buff 32)) (signer principal))
  (match (map-get? documents document-hash)
    doc-data 
      (let (
        (current-signatures (get signatures doc-data))
        (new-signatures (unwrap! (as-max-len? (append current-signatures signer) u5) (err u999)))
      )
        (map-set documents document-hash
          (merge doc-data { signatures: new-signatures })
        )
        (ok true)
      )
    ERR-DOCUMENT-NOT-FOUND
  )
)

(define-private (add-attestation-to-document (document-hash (buff 32)) (attestation-id uint))
  (match (map-get? documents document-hash)
    doc-data 
      (let (
        (current-attestations (get attestations doc-data))
        (new-attestations (unwrap! (as-max-len? (append current-attestations attestation-id) u10) (err u999)))
      )
        (map-set documents document-hash
          (merge doc-data { attestations: new-attestations })
        )
        (ok true)
      )
    ERR-DOCUMENT-NOT-FOUND
  )
)

;; Authority management functions
(define-public (register-authority 
  (authority principal)
  (authority-type uint)
  (authority-name (string-utf8 200))
  (jurisdiction (string-utf8 100))
  (public-key (buff 33))
  (authorized-types (list 20 uint))
)
  (let (
    (authority-id (+ (var-get authority-counter) u1))
  )
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= authority-type AUTHORITY-TYPE-GOVERNMENT) (<= authority-type AUTHORITY-TYPE-LEGAL)) ERR-INVALID-DOCUMENT-TYPE)
    
    ;; Register authority
    (map-set authorities authority {
      authority-id: authority-id,
      authority-type: authority-type,
      authority-name: authority-name,
      jurisdiction: jurisdiction,
      public-key: public-key,
      authorized-document-types: authorized-types,
      active: true,
      created-at: stacks-block-height,
      total-attestations: u0
    })
    
    ;; Set authority permissions
    (map-set authority-permissions authority authorized-types)
    
    ;; Update counter
    (var-set authority-counter authority-id)
    
    (ok authority-id)
  )
)

(define-public (deactivate-authority (authority principal))
  (match (map-get? authorities authority)
    auth-data 
      (begin
        (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
        (map-set authorities authority
          (merge auth-data { active: false })
        )
        (ok true)
      )
    ERR-AUTHORITY-NOT-FOUND
  )
)

;; Document registration and verification functions
(define-public (register-document 
  (document-hash (buff 32))
  (document-type uint)
  (issuing-authority principal)
  (expires-at (optional uint))
  (metadata (string-utf8 500))
)
  (let (
    (document-id (+ (var-get document-counter) u1))
  )
    (asserts! (is-valid-document-type document-type) ERR-INVALID-DOCUMENT-TYPE)
    (asserts! (is-authorized-authority issuing-authority document-type) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? documents document-hash)) ERR-ALREADY-VERIFIED)
    
    ;; Register document
    (map-set documents document-hash {
      document-id: document-id,
      document-type: document-type,
      owner: tx-sender,
      issuing-authority: issuing-authority,
      issued-at: stacks-block-height,
      expires-at: expires-at,
      verification-status: VERIFICATION-STATUS-PENDING,
      document-metadata: metadata,
      signatures: (list),
      attestations: (list),
      fraud-flags: u0
    })
    
    ;; Update counter
    (var-set document-counter document-id)
    
    (ok document-id)
  )
)

(define-public (verify-document 
  (document-hash (buff 32))
  (signature-hash (buff 32))
)
  (let (
    (doc-data (unwrap! (map-get? documents document-hash) ERR-DOCUMENT-NOT-FOUND))
  )
    (asserts! (is-authorized-authority tx-sender (get document-type doc-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get verification-status doc-data) VERIFICATION-STATUS-PENDING) ERR-ALREADY-VERIFIED)
    (asserts! (not (is-document-expired document-hash)) ERR-DOCUMENT-EXPIRED)
    
    ;; Add signature
    (try! (add-signature-to-document document-hash tx-sender))
    
    ;; Check if enough signatures collected
    (let (
      (updated-doc (unwrap! (map-get? documents document-hash) ERR-DOCUMENT-NOT-FOUND))
      (signature-count (len (get signatures updated-doc)))
    )
      (if (>= signature-count (var-get min-signatures-required))
        ;; Mark as verified
        (map-set documents document-hash
          (merge updated-doc { verification-status: VERIFICATION-STATUS-VERIFIED })
        )
        ;; Keep as pending
        true
      )
    )
    
    (ok true)
  )
)

(define-public (create-attestation 
  (document-hash (buff 32))
  (attestation-type uint)
  (attestation-data (string-utf8 1000))
  (signature-hash (buff 32))
)
  (let (
    (attestation-id (+ (var-get attestation-counter) u1))
    (doc-data (unwrap! (map-get? documents document-hash) ERR-DOCUMENT-NOT-FOUND))
  )
    (asserts! (is-authorized-authority tx-sender (get document-type doc-data)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-document-expired document-hash)) ERR-DOCUMENT-EXPIRED)
    
    ;; Create attestation
    (map-set attestations attestation-id {
      attestation-id: attestation-id,
      document-hash: document-hash,
      attestor: tx-sender,
      attestation-type: attestation-type,
      attestation-data: attestation-data,
      created-at: stacks-block-height,
      signature-hash: signature-hash,
      verified: true
    })
    
    ;; Add attestation to document
    (try! (add-attestation-to-document document-hash attestation-id))
    
    ;; Update authority statistics
    (match (map-get? authorities tx-sender)
      auth-data 
        (map-set authorities tx-sender
          (merge auth-data {
            total-attestations: (+ (get total-attestations auth-data) u1)
          })
        )
      true
    )
    
    ;; Update counter
    (var-set attestation-counter attestation-id)
    
    (ok attestation-id)
  )
)

;; Document relationship management
(define-public (link-documents 
  (primary-document (buff 32))
  (related-documents (list 10 (buff 32)))
)
  (let (
    (primary-doc (unwrap! (map-get? documents primary-document) ERR-DOCUMENT-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender (get owner primary-doc)) ERR-NOT-AUTHORIZED)
    
    ;; Set document relationships
    (map-set document-relationships primary-document related-documents)
    
    (ok true)
  )
)

;; Fraud detection and reporting
(define-public (report-fraud 
  (document-hash (buff 32))
  (fraud-type (string-utf8 200))
  (evidence (string-utf8 1000))
)
  (let (
    (report-id (+ u1 (get fraud-flags (unwrap! (map-get? documents document-hash) ERR-DOCUMENT-NOT-FOUND))))
    (doc-data (unwrap! (map-get? documents document-hash) ERR-DOCUMENT-NOT-FOUND))
  )
    (asserts! (var-get fraud-detection-enabled) ERR-NOT-AUTHORIZED)
    
    ;; Create fraud report
    (map-set fraud-reports report-id {
      reporter: tx-sender,
      document-hash: document-hash,
      fraud-type: fraud-type,
      evidence: evidence,
      reported-at: stacks-block-height,
      investigated: false
    })
    
    ;; Update document fraud flags
    (map-set documents document-hash
      (merge doc-data {
        fraud-flags: (+ (get fraud-flags doc-data) u1),
        verification-status: VERIFICATION-STATUS-REVOKED
      })
    )
    
    (ok report-id)
  )
)

(define-public (investigate-fraud-report 
  (report-id uint)
  (findings (string-utf8 500))
  (confirmed bool)
)
  (let (
    (report-data (unwrap! (map-get? fraud-reports report-id) ERR-DOCUMENT-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (asserts! (not (get investigated report-data)) ERR-ALREADY-VERIFIED)
    
    ;; Update fraud report
    (map-set fraud-reports report-id
      (merge report-data { investigated: true })
    )
    
    ;; If fraud confirmed, revoke document
    (if confirmed
      (match (map-get? documents (get document-hash report-data))
        doc-data 
          (map-set documents (get document-hash report-data)
            (merge doc-data { verification-status: VERIFICATION-STATUS-REVOKED })
          )
        true
      )
      ;; If fraud not confirmed, restore document status
      (match (map-get? documents (get document-hash report-data))
        doc-data 
          (map-set documents (get document-hash report-data)
            (merge doc-data {
              verification-status: VERIFICATION-STATUS-VERIFIED,
              fraud-flags: (if (> (get fraud-flags doc-data) u0) (- (get fraud-flags doc-data) u1) u0)
            })
          )
        true
      )
    )
    
    (ok confirmed)
  )
)

;; Compliance certificate management
(define-public (issue-compliance-certificate 
  (holder principal)
  (certificate-type uint)
  (valid-duration uint)
  (compliance-data (string-utf8 500))
)
  (let (
    (certificate-id (+ (var-get attestation-counter) u1000000)) ;; Use offset to avoid conflicts
    (valid-until (+ stacks-block-height valid-duration))
  )
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    
    ;; Issue certificate
    (map-set compliance-certificates certificate-id {
      certificate-id: certificate-id,
      holder: holder,
      certificate-type: certificate-type,
      issued-by: tx-sender,
      valid-from: stacks-block-height,
      valid-until: valid-until,
      compliance-data: compliance-data
    })
    
    (ok certificate-id)
  )
)

;; Administrative functions
(define-public (update-verification-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (var-set verification-fee new-fee)
    (ok true)
  )
)

(define-public (update-signature-requirements (new-requirement uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= new-requirement u1) (<= new-requirement u5)) ERR-INVALID-ATTESTATION)
    (var-set min-signatures-required new-requirement)
    (ok true)
  )
)

(define-public (toggle-fraud-detection)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (var-set fraud-detection-enabled (not (var-get fraud-detection-enabled)))
    (ok (var-get fraud-detection-enabled))
  )
)

;; title: document-verification
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

