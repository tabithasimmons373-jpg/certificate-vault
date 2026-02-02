;; Certificate Vault - On-Chain Educational Credential Management System
;; A decentralized platform for universities to issue verifiable academic certificates

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-CERTIFICATE-EXISTS (err u101))
(define-constant ERR-CERTIFICATE-NOT-FOUND (err u102))
(define-constant ERR-ALREADY-REVOKED (err u103))
(define-constant ERR-INSTITUTION-NOT-REGISTERED (err u104))
(define-constant ERR-INSTITUTION-EXISTS (err u105))
(define-constant ERR-INVALID-PARAMETERS (err u106))
(define-constant ERR-NOT-CERTIFICATE-HOLDER (err u107))
(define-constant ERR-TRANSFER-NOT-ALLOWED (err u108))
(define-constant ERR-ISSUER-NOT-AUTHORIZED (err u109))

;; Data Variables
(define-data-var contract-admin principal CONTRACT-OWNER)
(define-data-var total-certificates-issued uint u0)
(define-data-var total-institutions-registered uint u0)
(define-data-var total-certificates-revoked uint u0)
(define-data-var allow-transfers bool false)

;; Certificate structure with comprehensive metadata
(define-map certificates
  { certificate-id: (string-ascii 64) }
  {
    holder: principal,
    issuer: principal,
    institution: principal,
    credential-type: (string-utf8 100),
    student-id: (string-ascii 50),
    issue-date: uint,
    revoked: bool,
    revocation-date: (optional uint),
    revocation-reason: (optional (string-utf8 200)),
    metadata: (string-utf8 500)
  }
)

;; Track certificates by holder for enumeration
(define-map holder-certificates
  { holder: principal, index: uint }
  { certificate-id: (string-ascii 64) }
)

(define-map holder-certificate-count
  { holder: principal }
  { count: uint }
)

;; Track certificates by institution
(define-map institution-certificates
  { institution: principal, index: uint }
  { certificate-id: (string-ascii 64) }
)

(define-map institution-certificate-count
  { institution: principal }
  { count: uint }
)

;; Institution registry with metadata
(define-map registered-institutions
  { institution: principal }
  {
    name: (string-utf8 100),
    registration-date: uint,
    active: bool,
    country: (string-ascii 3),
    institution-type: (string-utf8 50),
    metadata: (string-utf8 300)
  }
)

;; Authorized issuers per institution
(define-map authorized-issuers
  { institution: principal, issuer: principal }
  { authorized: bool, authorization-date: uint }
)

;; Certificate verification log for auditing
(define-map verification-log
  { certificate-id: (string-ascii 64), verifier: principal, timestamp: uint }
  { verified: bool }
)

;; Private Functions

(define-private (is-contract-admin (caller principal))
  (is-eq caller (var-get contract-admin))
)

(define-private (is-institution-registered (institution principal))
  (match (map-get? registered-institutions { institution: institution })
    inst-data (get active inst-data)
    false
  )
)

(define-private (is-authorized-issuer (institution principal) (issuer principal))
  (match (map-get? authorized-issuers { institution: institution, issuer: issuer })
    auth-data (get authorized auth-data)
    false
  )
)

(define-private (increment-holder-count (holder principal))
  (let
    (
      (current-count (default-to u0 (get count (map-get? holder-certificate-count { holder: holder }))))
    )
    (map-set holder-certificate-count
      { holder: holder }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

(define-private (increment-institution-count (institution principal))
  (let
    (
      (current-count (default-to u0 (get count (map-get? institution-certificate-count { institution: institution }))))
    )
    (map-set institution-certificate-count
      { institution: institution }
      { count: (+ current-count u1) }
    )
    current-count
  )
)

;; Read-Only Functions

(define-read-only (get-certificate (certificate-id (string-ascii 64)))
  (map-get? certificates { certificate-id: certificate-id })
)

(define-read-only (get-institution-info (institution principal))
  (map-get? registered-institutions { institution: institution })
)

(define-read-only (is-certificate-valid (certificate-id (string-ascii 64)))
  (match (map-get? certificates { certificate-id: certificate-id })
    cert (ok (not (get revoked cert)))
    ERR-CERTIFICATE-NOT-FOUND
  )
)

(define-read-only (get-holder-certificate-at-index (holder principal) (index uint))
  (map-get? holder-certificates { holder: holder, index: index })
)

(define-read-only (get-holder-certificate-count (holder principal))
  (default-to u0 (get count (map-get? holder-certificate-count { holder: holder })))
)

(define-read-only (get-institution-certificate-at-index (institution principal) (index uint))
  (map-get? institution-certificates { institution: institution, index: index })
)

(define-read-only (get-institution-certificate-count (institution principal))
  (default-to u0 (get count (map-get? institution-certificate-count { institution: institution })))
)

(define-read-only (get-total-certificates-issued)
  (ok (var-get total-certificates-issued))
)

(define-read-only (get-total-institutions-registered)
  (ok (var-get total-institutions-registered))
)

(define-read-only (get-total-certificates-revoked)
  (ok (var-get total-certificates-revoked))
)

(define-read-only (check-issuer-authorization (institution principal) (issuer principal))
  (ok (is-authorized-issuer institution issuer))
)

(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

(define-read-only (are-transfers-allowed)
  (ok (var-get allow-transfers))
)

;; Public Functions - Administrative

(define-public (register-institution
    (institution principal)
    (name (string-utf8 100))
    (country (string-ascii 3))
    (institution-type (string-utf8 50))
    (metadata (string-utf8 300))
  )
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? registered-institutions { institution: institution })) ERR-INSTITUTION-EXISTS)
    (asserts! (> (len name) u0) ERR-INVALID-PARAMETERS)
    
    (map-set registered-institutions
      { institution: institution }
      {
        name: name,
        registration-date: stacks-block-height,
        active: true,
        country: country,
        institution-type: institution-type,
        metadata: metadata
      }
    )
    
    (var-set total-institutions-registered (+ (var-get total-institutions-registered) u1))
    (ok true)
  )
)

(define-public (deactivate-institution (institution principal))
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-institution-registered institution) ERR-INSTITUTION-NOT-REGISTERED)
    
    (match (map-get? registered-institutions { institution: institution })
      inst-data
        (begin
          (map-set registered-institutions
            { institution: institution }
            (merge inst-data { active: false })
          )
          (ok true)
        )
      ERR-INSTITUTION-NOT-REGISTERED
    )
  )
)

(define-public (authorize-issuer (institution principal) (issuer principal))
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-institution-registered institution) ERR-INSTITUTION-NOT-REGISTERED)
    
    (map-set authorized-issuers
      { institution: institution, issuer: issuer }
      { authorized: true, authorization-date: stacks-block-height }
    )
    (ok true)
  )
)

(define-public (revoke-issuer-authorization (institution principal) (issuer principal))
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    
    (match (map-get? authorized-issuers { institution: institution, issuer: issuer })
      auth-data
        (begin
          (map-set authorized-issuers
            { institution: institution, issuer: issuer }
            (merge auth-data { authorized: false })
          )
          (ok true)
        )
      (ok false)
    )
  )
)

(define-public (set-contract-admin (new-admin principal))
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

(define-public (toggle-transfers)
  (begin
    (asserts! (is-contract-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set allow-transfers (not (var-get allow-transfers)))
    (ok (var-get allow-transfers))
  )
)

;; Public Functions - Certificate Issuance

(define-public (issue-certificate
    (certificate-id (string-ascii 64))
    (holder principal)
    (institution principal)
    (credential-type (string-utf8 100))
    (student-id (string-ascii 50))
    (metadata (string-utf8 500))
  )
  (begin
    (asserts! (is-institution-registered institution) ERR-INSTITUTION-NOT-REGISTERED)
    (asserts! (is-authorized-issuer institution tx-sender) ERR-ISSUER-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? certificates { certificate-id: certificate-id })) ERR-CERTIFICATE-EXISTS)
    (asserts! (> (len certificate-id) u0) ERR-INVALID-PARAMETERS)
    (asserts! (> (len credential-type) u0) ERR-INVALID-PARAMETERS)
    
    (let
      (
        (holder-index (increment-holder-count holder))
        (institution-index (increment-institution-count institution))
      )
      
      (map-set certificates
        { certificate-id: certificate-id }
        {
          holder: holder,
          issuer: tx-sender,
          institution: institution,
          credential-type: credential-type,
          student-id: student-id,
          issue-date: stacks-block-height,
          revoked: false,
          revocation-date: none,
          revocation-reason: none,
          metadata: metadata
        }
      )
      
      (map-set holder-certificates
        { holder: holder, index: holder-index }
        { certificate-id: certificate-id }
      )
      
      (map-set institution-certificates
        { institution: institution, index: institution-index }
        { certificate-id: certificate-id }
      )
      
      (var-set total-certificates-issued (+ (var-get total-certificates-issued) u1))
      (ok certificate-id)
    )
  )
)

;; Public Functions - Certificate Management

(define-public (revoke-certificate
    (certificate-id (string-ascii 64))
    (reason (string-utf8 200))
  )
  (match (map-get? certificates { certificate-id: certificate-id })
    cert
      (begin
        (asserts! (or 
          (is-eq tx-sender (get institution cert))
          (is-authorized-issuer (get institution cert) tx-sender)
          (is-contract-admin tx-sender)
        ) ERR-NOT-AUTHORIZED)
        (asserts! (not (get revoked cert)) ERR-ALREADY-REVOKED)
        
        (map-set certificates
          { certificate-id: certificate-id }
          (merge cert {
            revoked: true,
            revocation-date: (some stacks-block-height),
            revocation-reason: (some reason)
          })
        )
        
        (var-set total-certificates-revoked (+ (var-get total-certificates-revoked) u1))
        (ok true)
      )
    ERR-CERTIFICATE-NOT-FOUND
  )
)

(define-public (transfer-certificate
    (certificate-id (string-ascii 64))
    (new-holder principal)
  )
  (begin
    (asserts! (var-get allow-transfers) ERR-TRANSFER-NOT-ALLOWED)
    
    (match (map-get? certificates { certificate-id: certificate-id })
      cert
        (begin
          (asserts! (is-eq tx-sender (get holder cert)) ERR-NOT-CERTIFICATE-HOLDER)
          (asserts! (not (get revoked cert)) ERR-ALREADY-REVOKED)
          
          (let
            (
              (new-holder-index (increment-holder-count new-holder))
            )
            
            (map-set certificates
              { certificate-id: certificate-id }
              (merge cert { holder: new-holder })
            )
            
            (map-set holder-certificates
              { holder: new-holder, index: new-holder-index }
              { certificate-id: certificate-id }
            )
            
            (ok true)
          )
        )
      ERR-CERTIFICATE-NOT-FOUND
    )
  )
)

;; Public Functions - Verification

(define-public (verify-certificate (certificate-id (string-ascii 64)))
  (match (map-get? certificates { certificate-id: certificate-id })
    cert
      (begin
        (map-set verification-log
          { certificate-id: certificate-id, verifier: tx-sender, timestamp: stacks-block-height }
          { verified: true }
        )
        (ok cert)
      )
    ERR-CERTIFICATE-NOT-FOUND
  )
)

;; title: certificate-vault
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

