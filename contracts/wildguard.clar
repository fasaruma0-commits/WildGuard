;; WildGuard - Wildlife Conservation Bounty System
;; A decentralized platform for incentivizing wildlife protection through blockchain bounties

;; ====================
;; CONSTANTS & ERRORS
;; ====================

(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_INVALID_AMOUNT (err u102))
(define-constant ERR_BOUNTY_EXPIRED (err u103))
(define-constant ERR_BOUNTY_INACTIVE (err u104))
(define-constant ERR_ALREADY_REPORTED (err u105))
(define-constant ERR_ALREADY_VERIFIED (err u106))
(define-constant ERR_INSUFFICIENT_FUNDS (err u107))
(define-constant ERR_INVALID_STATUS (err u108))
(define-constant ERR_NOT_VERIFIER (err u109))
(define-constant ERR_DUPLICATE_VERIFICATION (err u110))

;; Bounty status constants
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_PAUSED u2)
(define-constant STATUS_COMPLETED u3)
(define-constant STATUS_EXPIRED u4)

;; Report status constants  
(define-constant REPORT_PENDING u1)
(define-constant REPORT_VERIFIED u2)
(define-constant REPORT_REJECTED u3)
(define-constant REPORT_PAID u4)

;; ====================
;; DATA VARIABLES
;; ====================

(define-data-var bounty-counter uint u0)
(define-data-var report-counter uint u0)
(define-data-var total-bounties-created uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var min-verification-count uint u3)

;; ====================
;; DATA MAPS
;; ====================

;; Bounty data structure
(define-map bounties
  uint
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    location-area: (string-ascii 100),
    reward-amount: uint,
    deadline: uint,
    status: uint,
    reports-count: uint,
    funds-remaining: uint,
    species-focus: (string-ascii 50),
    verification-required: uint
  }
)

;; Report data structure
(define-map reports
  uint
  {
    bounty-id: uint,
    reporter: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    location: (string-ascii 100),
    evidence-hash: (string-ascii 64),
    timestamp: uint,
    status: uint,
    verification-count: uint,
    reward-claimed: bool,
    species-affected: (string-ascii 50),
    incident-type: (string-ascii 50)
  }
)

;; Authorized verifiers
(define-map verifiers
  principal
  {
    name: (string-ascii 50),
    organization: (string-ascii 100),
    active: bool,
    verifications-count: uint,
    reputation-score: uint
  }
)

;; Verification records
(define-map verifications
  {verifier: principal, report-id: uint}
  {
    verified: bool,
    timestamp: uint,
    notes: (string-ascii 200)
  }
)

;; User statistics
(define-map user-stats
  principal
  {
    bounties-created: uint,
    reports-submitted: uint,
    rewards-earned: uint,
    verifications-done: uint
  }
)

;; ====================
;; READ-ONLY FUNCTIONS
;; ====================

(define-read-only (get-bounty (bounty-id uint))
  (map-get? bounties bounty-id)
)

(define-read-only (get-report (report-id uint))
  (map-get? reports report-id)
)

(define-read-only (get-verifier (verifier principal))
  (map-get? verifiers verifier)
)

(define-read-only (get-verification (verifier principal) (report-id uint))
  (map-get? verifications {verifier: verifier, report-id: report-id})
)

(define-read-only (get-user-stats (user principal))
  (map-get? user-stats user)
)

(define-read-only (get-contract-stats)
  {
    total-bounties: (var-get total-bounties-created),
    total-rewards: (var-get total-rewards-distributed),
    active-bounties: (get-active-bounties-count),
    current-bounty-id: (var-get bounty-counter),
    current-report-id: (var-get report-counter)
  }
)

(define-read-only (get-active-bounties-count)
  ;; This is a simplified implementation
  ;; In a real contract, you might want to maintain this as a separate counter
  (var-get total-bounties-created)
)

(define-read-only (is-bounty-active (bounty-id uint))
  (match (get-bounty bounty-id)
    bounty (and 
      (is-eq (get status bounty) STATUS_ACTIVE)
      (< burn-block-height (get deadline bounty))
    )
    false
  )
)

(define-read-only (is-authorized-verifier (verifier principal))
  (match (get-verifier verifier)
    verifier-data (get active verifier-data)
    false
  )
)

(define-read-only (get-report-verification-status (report-id uint))
  (match (get-report report-id)
    report (some {
      report-id: report-id,
      verification-count: (get verification-count report),
      required-verifications: (var-get min-verification-count),
      is-verified: (>= (get verification-count report) (var-get min-verification-count)),
      status: (get status report)
    })
    none
  )
)

;; ====================
;; ADMIN FUNCTIONS
;; ====================

(define-public (add-verifier (verifier principal) (name (string-ascii 50)) (organization (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set verifiers verifier {
      name: name,
      organization: organization,
      active: true,
      verifications-count: u0,
      reputation-score: u100
    })
    (ok true)
  )
)

(define-public (deactivate-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (match (get-verifier verifier)
      verifier-data (begin
        (map-set verifiers verifier (merge verifier-data {active: false}))
        (ok true)
      )
      ERR_NOT_FOUND
    )
  )
)

(define-public (set-min-verification-count (count uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (and (>= count u1) (<= count u10)) ERR_INVALID_AMOUNT)
    (var-set min-verification-count count)
    (ok true)
  )
)

;; ====================
;; BOUNTY FUNCTIONS
;; ====================

(define-public (create-bounty 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (location-area (string-ascii 100))
  (reward-amount uint)
  (deadline uint)
  (species-focus (string-ascii 50))
)
  (let
    (
      (bounty-id (+ (var-get bounty-counter) u1))
    )
    (begin
      (asserts! (> reward-amount u0) ERR_INVALID_AMOUNT)
      (asserts! (> deadline burn-block-height) ERR_BOUNTY_EXPIRED)
      
      ;; Transfer funds to contract
      (try! (stx-transfer? reward-amount tx-sender (as-contract tx-sender)))
      
      ;; Create bounty
      (map-set bounties bounty-id {
        creator: tx-sender,
        title: title,
        description: description,
        location-area: location-area,
        reward-amount: reward-amount,
        deadline: deadline,
        status: STATUS_ACTIVE,
        reports-count: u0,
        funds-remaining: reward-amount,
        species-focus: species-focus,
        verification-required: (var-get min-verification-count)
      })
      
      ;; Update counters
      (var-set bounty-counter bounty-id)
      (var-set total-bounties-created (+ (var-get total-bounties-created) u1))
      
      ;; Update user stats
      (update-user-bounty-stats tx-sender)
      
      (ok bounty-id)
    )
  )
)

(define-public (pause-bounty (bounty-id uint))
  (match (get-bounty bounty-id)
    bounty (begin
      (asserts! (is-eq tx-sender (get creator bounty)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get status bounty) STATUS_ACTIVE) ERR_INVALID_STATUS)
      (map-set bounties bounty-id (merge bounty {status: STATUS_PAUSED}))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

(define-public (resume-bounty (bounty-id uint))
  (match (get-bounty bounty-id)
    bounty (begin
      (asserts! (is-eq tx-sender (get creator bounty)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get status bounty) STATUS_PAUSED) ERR_INVALID_STATUS)
      (asserts! (< burn-block-height (get deadline bounty)) ERR_BOUNTY_EXPIRED)
      (map-set bounties bounty-id (merge bounty {status: STATUS_ACTIVE}))
      (ok true)
    )
    ERR_NOT_FOUND
  )
)

;; ====================
;; REPORTING FUNCTIONS
;; ====================

(define-public (submit-report
  (bounty-id uint)
  (title (string-ascii 100))
  (description (string-ascii 500))
  (location (string-ascii 100))
  (evidence-hash (string-ascii 64))
  (species-affected (string-ascii 50))
  (incident-type (string-ascii 50))
)
  (let
    (
      (report-id (+ (var-get report-counter) u1))
    )
    (begin
      (asserts! (is-bounty-active bounty-id) ERR_BOUNTY_INACTIVE)
      
      ;; Create report
      (map-set reports report-id {
        bounty-id: bounty-id,
        reporter: tx-sender,
        title: title,
        description: description,
        location: location,
        evidence-hash: evidence-hash,
        timestamp: burn-block-height,
        status: REPORT_PENDING,
        verification-count: u0,
        reward-claimed: false,
        species-affected: species-affected,
        incident-type: incident-type
      })
      
      ;; Update bounty reports count
      (match (get-bounty bounty-id)
        bounty (map-set bounties bounty-id 
          (merge bounty {reports-count: (+ (get reports-count bounty) u1)})
        )
        false ;; Should not happen due to is-bounty-active check
      )
      
      ;; Update counters
      (var-set report-counter report-id)
      
      ;; Update user stats
      (update-user-report-stats tx-sender)
      
      (ok report-id)
    )
  )
)

;; ====================
;; VERIFICATION FUNCTIONS
;; ====================

(define-public (verify-report (report-id uint) (verified bool) (notes (string-ascii 200)))
  (begin
    (asserts! (is-authorized-verifier tx-sender) ERR_NOT_VERIFIER)
    
    ;; Check if already verified by this verifier
    (asserts! (is-none (get-verification tx-sender report-id)) ERR_DUPLICATE_VERIFICATION)
    
    (match (get-report report-id)
      report (begin
        (asserts! (is-eq (get status report) REPORT_PENDING) ERR_ALREADY_VERIFIED)
        
        ;; Record verification
        (map-set verifications {verifier: tx-sender, report-id: report-id} {
          verified: verified,
          timestamp: burn-block-height,
          notes: notes
        })
        
        ;; Update verification count if verified
        (let
          (
            (new-count (if verified (+ (get verification-count report) u1) (get verification-count report)))
            (required-count (var-get min-verification-count))
          )
          (begin
            (map-set reports report-id (merge report {verification-count: new-count}))
            
            ;; Check if report is now fully verified
            (if (>= new-count required-count)
              (begin
                (map-set reports report-id (merge report {
                  verification-count: new-count,
                  status: REPORT_VERIFIED
                }))
                true
              )
              true
            )
            
            ;; Update verifier stats
            (update-verifier-stats tx-sender)
            (update-user-verification-stats tx-sender)
            
            (ok true)
          )
        )
      )
      ERR_NOT_FOUND
    )
  )
)

;; ====================
;; REWARD FUNCTIONS
;; ====================

(define-public (claim-reward (report-id uint))
  (match (get-report report-id)
    report (begin
      (asserts! (is-eq tx-sender (get reporter report)) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get status report) REPORT_VERIFIED) ERR_INVALID_STATUS)
      (asserts! (not (get reward-claimed report)) ERR_ALREADY_REPORTED)
      
      (match (get-bounty (get bounty-id report))
        bounty (begin
          (asserts! (> (get funds-remaining bounty) u0) ERR_INSUFFICIENT_FUNDS)
          
          ;; Calculate reward (could be split among multiple reports)
          (let
            (
              (reward-per-report (/ (get reward-amount bounty) (max-uint (get reports-count bounty) u1)))
              (actual-reward (min-uint reward-per-report (get funds-remaining bounty)))
            )
            (begin
              ;; Transfer reward to reporter
              (try! (as-contract (stx-transfer? actual-reward tx-sender (get reporter report))))
              
              ;; Update report status
              (map-set reports report-id (merge report {
                reward-claimed: true,
                status: REPORT_PAID
              }))
              
              ;; Update bounty funds
              (map-set bounties (get bounty-id report) (merge bounty {
                funds-remaining: (- (get funds-remaining bounty) actual-reward)
              }))
              
              ;; Update statistics
              (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) actual-reward))
              (update-user-reward-stats tx-sender actual-reward)
              
              (ok actual-reward)
            )
          )
        )
        ERR_NOT_FOUND
      )
    )
    ERR_NOT_FOUND
  )
)

;; ====================
;; HELPER FUNCTIONS
;; ====================

(define-private (process-verified-report (report-id uint))
  ;; Additional processing when a report gets verified
  ;; Could include notifications, additional validations, etc.
  (ok true)
)

(define-private (update-user-bounty-stats (user principal))
  (let
    (
      (current-stats (default-to 
        {bounties-created: u0, reports-submitted: u0, rewards-earned: u0, verifications-done: u0}
        (get-user-stats user)
      ))
    )
    (map-set user-stats user (merge current-stats {
      bounties-created: (+ (get bounties-created current-stats) u1)
    }))
  )
)

(define-private (update-user-report-stats (user principal))
  (let
    (
      (current-stats (default-to 
        {bounties-created: u0, reports-submitted: u0, rewards-earned: u0, verifications-done: u0}
        (get-user-stats user)
      ))
    )
    (map-set user-stats user (merge current-stats {
      reports-submitted: (+ (get reports-submitted current-stats) u1)
    }))
  )
)

(define-private (update-user-reward-stats (user principal) (reward uint))
  (let
    (
      (current-stats (default-to 
        {bounties-created: u0, reports-submitted: u0, rewards-earned: u0, verifications-done: u0}
        (get-user-stats user)
      ))
    )
    (map-set user-stats user (merge current-stats {
      rewards-earned: (+ (get rewards-earned current-stats) reward)
    }))
  )
)

(define-private (update-user-verification-stats (user principal))
  (let
    (
      (current-stats (default-to 
        {bounties-created: u0, reports-submitted: u0, rewards-earned: u0, verifications-done: u0}
        (get-user-stats user)
      ))
    )
    (map-set user-stats user (merge current-stats {
      verifications-done: (+ (get verifications-done current-stats) u1)
    }))
  )
)

(define-private (min-uint (a uint) (b uint))
  (if (< a b) a b)
)

(define-private (max-uint (a uint) (b uint))
  (if (> a b) a b)
)

(define-private (update-verifier-stats (verifier principal))
  (match (get-verifier verifier)
    verifier-data (map-set verifiers verifier (merge verifier-data {
      verifications-count: (+ (get verifications-count verifier-data) u1),
      reputation-score: (min-uint (+ (get reputation-score verifier-data) u1) u1000)
    }))
    false
  )
)

;; ====================
;; EMERGENCY FUNCTIONS
;; ====================

(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    ;; Emergency pause functionality could be implemented here
    (ok true)
  )
)

;; ====================
;; INITIALIZATION
;; ====================

;; Initialize the contract owner as the first verifier
(map-set verifiers CONTRACT_OWNER {
  name: "System Admin",
  organization: "WildGuard",
  active: true,
  verifications-count: u0,
  reputation-score: u1000
})

