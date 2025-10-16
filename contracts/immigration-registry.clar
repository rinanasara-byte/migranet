;; MigraNet Immigration Registry Contract
;; Manages visa applications, permits, and immigration records

;; Constants
(define-constant ERR-NOT-AUTHORIZED (err u1001))
(define-constant ERR-APPLICATION-NOT-FOUND (err u1002))
(define-constant ERR-INVALID-STATUS (err u1003))
(define-constant ERR-INSUFFICIENT-FUNDS (err u1004))
(define-constant ERR-EXPIRED-PERMIT (err u1005))
(define-constant ERR-INVALID-APPLICATION-TYPE (err u1006))
(define-constant ERR-DUPLICATE-APPLICATION (err u1007))
(define-constant ERR-PERMIT-NOT-FOUND (err u1008))
(define-constant ERR-INVALID-DURATION (err u1009))
(define-constant ERR-ALREADY-PROCESSED (err u1010))
(define-constant ERR-APPEAL-PERIOD-EXPIRED (err u1011))

;; Contract deployer (Immigration Authority)
(define-constant CONTRACT-DEPLOYER tx-sender)

;; Application status constants
(define-constant STATUS-SUBMITTED u0)
(define-constant STATUS-UNDER-REVIEW u1)
(define-constant STATUS-APPROVED u2)
(define-constant STATUS-DENIED u3)
(define-constant STATUS-PENDING-DOCUMENTS u4)
(define-constant STATUS-APPEALED u5)
(define-constant STATUS-CANCELLED u6)

;; Application type constants
(define-constant TYPE-TOURIST-VISA u1)
(define-constant TYPE-BUSINESS-VISA u2)
(define-constant TYPE-STUDENT-VISA u3)
(define-constant TYPE-WORK-VISA u4)
(define-constant TYPE-FAMILY-VISA u5)
(define-constant TYPE-TRANSIT-VISA u6)
(define-constant TYPE-RESIDENCE-PERMIT u7)
(define-constant TYPE-WORK-PERMIT u8)

;; Permit status constants
(define-constant PERMIT-STATUS-ACTIVE u1)
(define-constant PERMIT-STATUS-EXPIRED u2)
(define-constant PERMIT-STATUS-REVOKED u3)
(define-constant PERMIT-STATUS-SUSPENDED u4)

;; System parameters
(define-data-var application-counter uint u0)
(define-data-var permit-counter uint u0)
(define-data-var appeal-counter uint u0)
(define-data-var base-processing-fee uint u1000000) ;; 1 STX base fee
(define-data-var appeal-period-blocks uint u1440) ;; 10 days to appeal
(define-data-var max-permit-duration uint u365) ;; 1 year maximum duration

;; Data structures
(define-map applications uint {
  applicant: principal,
  application-type: uint,
  applicant-name: (string-utf8 100),
  origin-country: (string-utf8 50),
  destination-country: (string-utf8 50),
  purpose: (string-utf8 200),
  requested-duration: uint, ;; in days
  status: uint,
  submitted-at: uint,
  processed-at: (optional uint),
  processing-officer: (optional principal),
  fee-paid: uint,
  decision-reason: (optional (string-utf8 500)),
  supporting-documents: (list 10 (buff 32))
})

(define-map permits uint {
  holder: principal,
  permit-type: uint,
  application-id: uint,
  issued-at: uint,
  expires-at: uint,
  status: uint,
  issuing-authority: principal,
  conditions: (optional (string-utf8 500)),
  renewal-count: uint
})

(define-map appeals uint {
  appellant: principal,
  application-id: uint,
  appeal-reason: (string-utf8 1000),
  submitted-at: uint,
  status: uint,
  reviewing-officer: (optional principal),
  decision: (optional (string-utf8 500)),
  decided-at: (optional uint)
})

(define-map application-fees uint uint) ;; application-type -> fee amount
(define-map authorized-officers principal bool)
(define-map applicant-history principal (list 50 uint)) ;; List of application IDs
(define-map compliance-records principal {
  total-applications: uint,
  approved-applications: uint,
  violations: uint,
  last-entry: (optional uint),
  blacklisted: bool
})

(define-map processing-statistics uint {
  total-applications: uint,
  approved-applications: uint,
  denied-applications: uint,
  pending-applications: uint,
  average-processing-time: uint
})

;; Read-only functions
(define-read-only (get-application (application-id uint))
  (map-get? applications application-id)
)

(define-read-only (get-permit (permit-id uint))
  (map-get? permits permit-id)
)

(define-read-only (get-appeal (appeal-id uint))
  (map-get? appeals appeal-id)
)

(define-read-only (get-application-fee (application-type uint))
  (default-to (var-get base-processing-fee) (map-get? application-fees application-type))
)

(define-read-only (get-applicant-history (applicant principal))
  (default-to (list) (map-get? applicant-history applicant))
)

(define-read-only (get-compliance-record (applicant principal))
  (map-get? compliance-records applicant)
)

(define-read-only (is-authorized-officer (officer principal))
  (default-to false (map-get? authorized-officers officer))
)

(define-read-only (get-system-stats)
  {
    total-applications: (var-get application-counter),
    total-permits: (var-get permit-counter),
    total-appeals: (var-get appeal-counter),
    base-fee: (var-get base-processing-fee)
  }
)

(define-read-only (calculate-processing-fee (application-type uint) (duration uint))
  (let (
    (base-fee (get-application-fee application-type))
    (duration-factor (if (> duration u30) (/ duration u30) u1))
  )
    (* base-fee duration-factor)
  )
)

;; Private functions
(define-private (is-valid-application-type (app-type uint))
  (and (>= app-type TYPE-TOURIST-VISA) (<= app-type TYPE-WORK-PERMIT))
)

(define-private (is-valid-status (status uint))
  (and (>= status STATUS-SUBMITTED) (<= status STATUS-CANCELLED))
)

(define-private (add-to-applicant-history (applicant principal) (application-id uint))
  (let (
    (current-history (get-applicant-history applicant))
    (new-history (unwrap! (as-max-len? (append current-history application-id) u50) (err u999)))
  )
    (map-set applicant-history applicant new-history)
    (ok true)
  )
)

(define-private (update-compliance-record (applicant principal) (approved bool))
  (let (
    (current-record (default-to {
      total-applications: u0,
      approved-applications: u0,
      violations: u0,
      last-entry: none,
      blacklisted: false
    } (map-get? compliance-records applicant)))
  )
    (map-set compliance-records applicant {
      total-applications: (+ (get total-applications current-record) u1),
      approved-applications: (if approved 
                               (+ (get approved-applications current-record) u1)
                               (get approved-applications current-record)),
      violations: (get violations current-record),
      last-entry: (some stacks-block-height),
      blacklisted: (get blacklisted current-record)
    })
    (ok true)
  )
)

;; Application management functions
(define-public (submit-application 
  (application-type uint)
  (applicant-name (string-utf8 100))
  (origin-country (string-utf8 50))
  (destination-country (string-utf8 50))
  (purpose (string-utf8 200))
  (requested-duration uint)
  (supporting-documents (list 10 (buff 32)))
)
  (let (
    (application-id (+ (var-get application-counter) u1))
    (processing-fee (calculate-processing-fee application-type requested-duration))
  )
    (asserts! (is-valid-application-type application-type) ERR-INVALID-APPLICATION-TYPE)
    (asserts! (and (> requested-duration u0) (<= requested-duration (var-get max-permit-duration))) ERR-INVALID-DURATION)
    
    ;; Check if applicant is blacklisted
    (match (get-compliance-record tx-sender)
      record (asserts! (not (get blacklisted record)) ERR-NOT-AUTHORIZED)
      true
    )
    
    ;; Pay processing fee
    (try! (stx-transfer? processing-fee tx-sender (as-contract tx-sender)))
    
    ;; Create application record
    (map-set applications application-id {
      applicant: tx-sender,
      application-type: application-type,
      applicant-name: applicant-name,
      origin-country: origin-country,
      destination-country: destination-country,
      purpose: purpose,
      requested-duration: requested-duration,
      status: STATUS-SUBMITTED,
      submitted-at: stacks-block-height,
      processed-at: none,
      processing-officer: none,
      fee-paid: processing-fee,
      decision-reason: none,
      supporting-documents: supporting-documents
    })
    
    ;; Update counters and history
    (var-set application-counter application-id)
    (try! (add-to-applicant-history tx-sender application-id))
    
    (ok application-id)
  )
)

(define-public (update-application-status 
  (application-id uint)
  (new-status uint)
  (decision-reason (optional (string-utf8 500)))
)
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
  )
    (asserts! (is-authorized-officer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)
    (asserts! (not (is-eq (get status application) new-status)) ERR-ALREADY-PROCESSED)
    
    ;; Update application
    (map-set applications application-id
      (merge application {
        status: new-status,
        processed-at: (some stacks-block-height),
        processing-officer: (some tx-sender),
        decision-reason: decision-reason
      })
    )
    
    ;; Update compliance record if final decision
    (if (or (is-eq new-status STATUS-APPROVED) (is-eq new-status STATUS-DENIED))
      (unwrap! (update-compliance-record (get applicant application) (is-eq new-status STATUS-APPROVED)) (err u998))
      true
    )
    
    ;; Issue permit if approved and return success
    (let (
      (permit-result (if (is-eq new-status STATUS-APPROVED)
                       (unwrap! (issue-permit application-id) (err u997))
                       u0))
    )
      (ok permit-result)
    )
  )
)

(define-public (issue-permit (application-id uint))
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
    (permit-id (+ (var-get permit-counter) u1))
    (expires-at (+ stacks-block-height (* (get requested-duration application) u144))) ;; Assuming 144 blocks/day
  )
    (asserts! (is-authorized-officer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status application) STATUS-APPROVED) ERR-INVALID-STATUS)
    
    ;; Create permit
    (map-set permits permit-id {
      holder: (get applicant application),
      permit-type: (get application-type application),
      application-id: application-id,
      issued-at: stacks-block-height,
      expires-at: expires-at,
      status: PERMIT-STATUS-ACTIVE,
      issuing-authority: tx-sender,
      conditions: none,
      renewal-count: u0
    })
    
    ;; Update counter
    (var-set permit-counter permit-id)
    
    (ok permit-id)
  )
)

(define-public (renew-permit 
  (permit-id uint)
  (extension-period uint)
  (renewal-reason (string-utf8 500))
)
  (let (
    (permit (unwrap! (map-get? permits permit-id) ERR-PERMIT-NOT-FOUND))
    (new-expiry (+ (get expires-at permit) (* extension-period u144)))
    (renewal-fee (calculate-processing-fee (get permit-type permit) extension-period))
  )
    (asserts! (is-eq tx-sender (get holder permit)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status permit) PERMIT-STATUS-ACTIVE) ERR-INVALID-STATUS)
    (asserts! (> (get expires-at permit) stacks-block-height) ERR-EXPIRED-PERMIT)
    (asserts! (> extension-period u0) ERR-INVALID-DURATION)
    
    ;; Pay renewal fee
    (try! (stx-transfer? renewal-fee tx-sender (as-contract tx-sender)))
    
    ;; Update permit
    (map-set permits permit-id
      (merge permit {
        expires-at: new-expiry,
        renewal-count: (+ (get renewal-count permit) u1),
        conditions: (some renewal-reason)
      })
    )
    
    (ok new-expiry)
  )
)

;; Appeal process functions
(define-public (submit-appeal 
  (application-id uint)
  (appeal-reason (string-utf8 1000))
)
  (let (
    (application (unwrap! (map-get? applications application-id) ERR-APPLICATION-NOT-FOUND))
    (appeal-id (+ (var-get appeal-counter) u1))
    (appeal-deadline (+ (unwrap! (get processed-at application) ERR-INVALID-STATUS) (var-get appeal-period-blocks)))
  )
    (asserts! (is-eq tx-sender (get applicant application)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status application) STATUS-DENIED) ERR-INVALID-STATUS)
    (asserts! (<= stacks-block-height appeal-deadline) ERR-APPEAL-PERIOD-EXPIRED)
    
    ;; Create appeal record
    (map-set appeals appeal-id {
      appellant: tx-sender,
      application-id: application-id,
      appeal-reason: appeal-reason,
      submitted-at: stacks-block-height,
      status: STATUS-SUBMITTED,
      reviewing-officer: none,
      decision: none,
      decided-at: none
    })
    
    ;; Update application status
    (map-set applications application-id
      (merge application { status: STATUS-APPEALED })
    )
    
    ;; Update counter
    (var-set appeal-counter appeal-id)
    
    (ok appeal-id)
  )
)

(define-public (process-appeal 
  (appeal-id uint)
  (decision (string-utf8 500))
  (approved bool)
)
  (let (
    (appeal (unwrap! (map-get? appeals appeal-id) ERR-APPLICATION-NOT-FOUND))
    (application (unwrap! (map-get? applications (get application-id appeal)) ERR-APPLICATION-NOT-FOUND))
  )
    (asserts! (is-authorized-officer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status appeal) STATUS-SUBMITTED) ERR-ALREADY-PROCESSED)
    
    ;; Update appeal
    (map-set appeals appeal-id
      (merge appeal {
        status: (if approved STATUS-APPROVED STATUS-DENIED),
        reviewing-officer: (some tx-sender),
        decision: (some decision),
        decided-at: (some stacks-block-height)
      })
    )
    
    ;; Update original application if appeal approved
    (if approved
      (begin
        (map-set applications (get application-id appeal)
          (merge application { status: STATUS-APPROVED })
        )
        (unwrap! (issue-permit (get application-id appeal)) (err u996))
      )
      u0
    )
    
    (ok true)
  )
)

;; Compliance and violation tracking
(define-public (report-violation 
  (violator principal)
  (violation-type (string-utf8 200))
  (severity uint)
)
  (let (
    (current-record (default-to {
      total-applications: u0,
      approved-applications: u0,
      violations: u0,
      last-entry: none,
      blacklisted: false
    } (map-get? compliance-records violator)))
  )
    (asserts! (is-authorized-officer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= severity u1) (<= severity u5)) ERR-INVALID-STATUS)
    
    ;; Update compliance record
    (map-set compliance-records violator
      (merge current-record {
        violations: (+ (get violations current-record) u1),
        blacklisted: (or (get blacklisted current-record) (>= severity u4))
      })
    )
    
    (ok true)
  )
)

(define-public (revoke-permit 
  (permit-id uint)
  (revocation-reason (string-utf8 500))
)
  (let (
    (permit (unwrap! (map-get? permits permit-id) ERR-PERMIT-NOT-FOUND))
  )
    (asserts! (is-authorized-officer tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status permit) PERMIT-STATUS-ACTIVE) ERR-INVALID-STATUS)
    
    ;; Update permit status
    (map-set permits permit-id
      (merge permit {
        status: PERMIT-STATUS-REVOKED,
        conditions: (some revocation-reason)
      })
    )
    
    ;; Report violation (convert to shorter string type)
    (try! (report-violation (get holder permit) u"Permit revoked" u3))
    
    (ok true)
  )
)

;; Administrative functions
(define-public (authorize-officer (officer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (map-set authorized-officers officer true)
    (ok true)
  )
)

(define-public (revoke-officer-authorization (officer principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (map-delete authorized-officers officer)
    (ok true)
  )
)

(define-public (update-application-fee (application-type uint) (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-application-type application-type) ERR-INVALID-APPLICATION-TYPE)
    (map-set application-fees application-type new-fee)
    (ok true)
  )
)

(define-public (update-system-parameters 
  (new-base-fee uint)
  (new-appeal-period uint)
  (new-max-duration uint)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-DEPLOYER) ERR-NOT-AUTHORIZED)
    (var-set base-processing-fee new-base-fee)
    (var-set appeal-period-blocks new-appeal-period)
    (var-set max-permit-duration new-max-duration)
    (ok true)
  )
)

;; title: immigration-registry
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

