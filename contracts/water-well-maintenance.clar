;; Water Well Maintenance Tracker Smart Contract
;; A blockchain-based system for managing water well maintenance visits and quality reports

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-well-inactive (err u105))
(define-constant err-invalid-role (err u106))
(define-constant err-not-well-owner (err u107))
(define-constant err-invalid-quality-reading (err u108))
(define-constant err-future-date (err u109))
(define-constant err-maintenance-overdue (err u110))

;; Role constants
(define-constant role-none u0)
(define-constant role-operator u1)
(define-constant role-technician u2)
(define-constant role-inspector u3)
(define-constant role-admin u4)

;; Well status constants
(define-constant status-active u1)
(define-constant status-inactive u2)
(define-constant status-maintenance u3)
(define-constant status-failed-quality u4)

;; Quality test result constants
(define-constant quality-pass u1)
(define-constant quality-fail u2)
(define-constant quality-conditional u3)

;; Data Variables
(define-data-var well-id-nonce uint u0)
(define-data-var maintenance-id-nonce uint u0)
(define-data-var quality-report-id-nonce uint u0)
(define-data-var maintenance-interval-days uint u90)
(define-data-var quality-test-interval-days uint u180)

;; Data Maps

;; User roles and permissions
(define-map user-roles
  principal
  {
    role: uint,
    authorized-by: principal,
    authorized-at: uint,
    is-active: bool
  }
)

;; Well registry
(define-map wells
  uint
  {
    owner: principal,
    latitude: int,
    longitude: int,
    depth-meters: uint,
    installation-date: uint,
    well-type: (string-ascii 50),
    status: uint,
    last-maintenance: uint,
    last-quality-test: uint,
    total-maintenance-visits: uint,
    total-quality-tests: uint,
    is-active: bool
  }
)

;; Maintenance visit records
(define-map maintenance-visits
  uint
  {
    well-id: uint,
    technician: principal,
    visit-date: uint,
    duration-hours: uint,
    activities-performed: (string-ascii 500),
    equipment-replaced: (string-ascii 300),
    parts-cost: uint,
    labor-cost: uint,
    completion-status: (string-ascii 50),
    notes: (string-ascii 500),
    verified-by: (optional principal),
    verification-date: (optional uint)
  }
)

;; Water quality test results
(define-map quality-reports
  uint
  {
    well-id: uint,
    inspector: principal,
    sample-date: uint,
    lab-name: (string-ascii 100),
    ph-level: uint,
    turbidity-ntu: uint,
    total-coliform-cfu: uint,
    ecoli-cfu: uint,
    nitrate-mgl: uint,
    fluoride-mgl: uint,
    arsenic-ppb: uint,
    test-result: uint,
    recommendations: (string-ascii 500),
    verified-by: (optional principal),
    verification-date: (optional uint)
  }
)

;; Well maintenance history tracking
(define-map well-maintenance-history
  { well-id: uint, maintenance-id: uint }
  bool
)

;; Well quality history tracking
(define-map well-quality-history
  { well-id: uint, report-id: uint }
  bool
)

;; Authorized technicians for specific wells
(define-map well-authorized-technicians
  { well-id: uint, technician: principal }
  bool
)

;; Public functions

;; Role management functions
(define-public (grant-role (user principal) (role uint))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-admin tx-sender)) err-owner-only)
    (asserts! (and (>= role role-operator) (<= role role-admin)) err-invalid-role)
    (ok (map-set user-roles user {
      role: role,
      authorized-by: tx-sender,
      authorized-at: stacks-block-height,
      is-active: true
    }))
  )
)

(define-public (revoke-role (user principal))
  (begin
    (asserts! (or (is-eq tx-sender contract-owner) (is-admin tx-sender)) err-owner-only)
    (ok (map-set user-roles user {
      role: role-none,
      authorized-by: tx-sender,
      authorized-at: stacks-block-height,
      is-active: false
    }))
  )
)

;; Well registration and management
(define-public (register-well 
  (latitude int) 
  (longitude int) 
  (depth-meters uint) 
  (installation-date uint)
  (well-type (string-ascii 50)))
  (let
    (
      (new-well-id (+ (var-get well-id-nonce) u1))
    )
    (asserts! (is-operator-or-admin tx-sender) err-unauthorized)
    (asserts! (> depth-meters u0) err-invalid-data)
    (asserts! (<= installation-date stacks-block-height) err-future-date)
    (map-set wells new-well-id {
      owner: tx-sender,
      latitude: latitude,
      longitude: longitude,
      depth-meters: depth-meters,
      installation-date: installation-date,
      well-type: well-type,
      status: status-active,
      last-maintenance: u0,
      last-quality-test: u0,
      total-maintenance-visits: u0,
      total-quality-tests: u0,
      is-active: true
    })
    (var-set well-id-nonce new-well-id)
    (ok new-well-id)
  )
)

(define-public (update-well-status (well-id uint) (new-status uint))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
    )
    (asserts! (is-well-owner well-id tx-sender) err-not-well-owner)
    (asserts! (and (>= new-status status-active) (<= new-status status-failed-quality)) err-invalid-data)
    (ok (map-set wells well-id (merge well { status: new-status })))
  )
)

(define-public (deactivate-well (well-id uint))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
    )
    (asserts! (is-well-owner well-id tx-sender) err-not-well-owner)
    (ok (map-set wells well-id (merge well { is-active: false, status: status-inactive })))
  )
)

(define-public (authorize-technician (well-id uint) (technician principal))
  (begin
    (asserts! (is-well-owner well-id tx-sender) err-not-well-owner)
    (asserts! (is-technician technician) err-invalid-role)
    (ok (map-set well-authorized-technicians { well-id: well-id, technician: technician } true))
  )
)

(define-public (revoke-technician-authorization (well-id uint) (technician principal))
  (begin
    (asserts! (is-well-owner well-id tx-sender) err-not-well-owner)
    (ok (map-delete well-authorized-technicians { well-id: well-id, technician: technician }))
  )
)

;; Maintenance visit logging
(define-public (log-maintenance-visit
  (well-id uint)
  (visit-date uint)
  (duration-hours uint)
  (activities-performed (string-ascii 500))
  (equipment-replaced (string-ascii 300))
  (parts-cost uint)
  (labor-cost uint)
  (completion-status (string-ascii 50))
  (notes (string-ascii 500)))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
      (new-maintenance-id (+ (var-get maintenance-id-nonce) u1))
    )
    (asserts! (is-technician tx-sender) err-unauthorized)
    (asserts! (get is-active well) err-well-inactive)
    (asserts! (<= visit-date stacks-block-height) err-future-date)
    (asserts! (or 
      (is-well-owner well-id tx-sender)
      (default-to false (map-get? well-authorized-technicians { well-id: well-id, technician: tx-sender }))
    ) err-unauthorized)
    
    (map-set maintenance-visits new-maintenance-id {
      well-id: well-id,
      technician: tx-sender,
      visit-date: visit-date,
      duration-hours: duration-hours,
      activities-performed: activities-performed,
      equipment-replaced: equipment-replaced,
      parts-cost: parts-cost,
      labor-cost: labor-cost,
      completion-status: completion-status,
      notes: notes,
      verified-by: none,
      verification-date: none
    })
    
    (map-set well-maintenance-history { well-id: well-id, maintenance-id: new-maintenance-id } true)
    
    (map-set wells well-id (merge well {
      last-maintenance: visit-date,
      total-maintenance-visits: (+ (get total-maintenance-visits well) u1),
      status: status-active
    }))
    
    (var-set maintenance-id-nonce new-maintenance-id)
    (ok new-maintenance-id)
  )
)

(define-public (verify-maintenance-visit (maintenance-id uint))
  (let
    (
      (visit (unwrap! (map-get? maintenance-visits maintenance-id) err-not-found))
    )
    (asserts! (is-inspector-or-admin tx-sender) err-unauthorized)
    (ok (map-set maintenance-visits maintenance-id (merge visit {
      verified-by: (some tx-sender),
      verification-date: (some stacks-block-height)
    })))
  )
)

;; Water quality reporting
(define-public (submit-quality-report
  (well-id uint)
  (sample-date uint)
  (lab-name (string-ascii 100))
  (ph-level uint)
  (turbidity-ntu uint)
  (total-coliform-cfu uint)
  (ecoli-cfu uint)
  (nitrate-mgl uint)
  (fluoride-mgl uint)
  (arsenic-ppb uint)
  (test-result uint)
  (recommendations (string-ascii 500)))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
      (new-report-id (+ (var-get quality-report-id-nonce) u1))
    )
    (asserts! (is-inspector-or-admin tx-sender) err-unauthorized)
    (asserts! (get is-active well) err-well-inactive)
    (asserts! (<= sample-date stacks-block-height) err-future-date)
    (asserts! (and (>= ph-level u0) (<= ph-level u1400)) err-invalid-quality-reading)
    (asserts! (and (>= test-result quality-pass) (<= test-result quality-conditional)) err-invalid-data)
    
    (map-set quality-reports new-report-id {
      well-id: well-id,
      inspector: tx-sender,
      sample-date: sample-date,
      lab-name: lab-name,
      ph-level: ph-level,
      turbidity-ntu: turbidity-ntu,
      total-coliform-cfu: total-coliform-cfu,
      ecoli-cfu: ecoli-cfu,
      nitrate-mgl: nitrate-mgl,
      fluoride-mgl: fluoride-mgl,
      arsenic-ppb: arsenic-ppb,
      test-result: test-result,
      recommendations: recommendations,
      verified-by: none,
      verification-date: none
    })
    
    (map-set well-quality-history { well-id: well-id, report-id: new-report-id } true)
    
    (let
      (
        (new-status (if (is-eq test-result quality-fail) status-failed-quality status-active))
      )
      (map-set wells well-id (merge well {
        last-quality-test: sample-date,
        total-quality-tests: (+ (get total-quality-tests well) u1),
        status: new-status
      }))
    )
    
    (var-set quality-report-id-nonce new-report-id)
    (ok new-report-id)
  )
)

(define-public (verify-quality-report (report-id uint))
  (let
    (
      (report (unwrap! (map-get? quality-reports report-id) err-not-found))
    )
    (asserts! (is-admin tx-sender) err-unauthorized)
    (ok (map-set quality-reports report-id (merge report {
      verified-by: (some tx-sender),
      verification-date: (some stacks-block-height)
    })))
  )
)

;; Administrative functions
(define-public (set-maintenance-interval (days uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> days u0) err-invalid-data)
    (ok (var-set maintenance-interval-days days))
  )
)

(define-public (set-quality-test-interval (days uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> days u0) err-invalid-data)
    (ok (var-set quality-test-interval-days days))
  )
)

;; Read-only functions

(define-read-only (get-user-role (user principal))
  (ok (map-get? user-roles user))
)

(define-read-only (get-well-info (well-id uint))
  (ok (map-get? wells well-id))
)

(define-read-only (get-maintenance-visit (maintenance-id uint))
  (ok (map-get? maintenance-visits maintenance-id))
)

(define-read-only (get-quality-report (report-id uint))
  (ok (map-get? quality-reports report-id))
)

(define-read-only (is-maintenance-due (well-id uint))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
      (last-maintenance (get last-maintenance well))
      (interval (var-get maintenance-interval-days))
    )
    (if (is-eq last-maintenance u0)
      (ok true)
      (ok (>= (- stacks-block-height last-maintenance) interval))
    )
  )
)

(define-read-only (is-quality-test-due (well-id uint))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
      (last-test (get last-quality-test well))
      (interval (var-get quality-test-interval-days))
    )
    (if (is-eq last-test u0)
      (ok true)
      (ok (>= (- stacks-block-height last-test) interval))
    )
  )
)

(define-read-only (get-well-compliance-status (well-id uint))
  (let
    (
      (well (unwrap! (map-get? wells well-id) err-not-found))
      (maintenance-due (unwrap-panic (is-maintenance-due well-id)))
      (quality-test-due (unwrap-panic (is-quality-test-due well-id)))
    )
    (ok {
      well-id: well-id,
      is-active: (get is-active well),
      status: (get status well),
      maintenance-due: maintenance-due,
      quality-test-due: quality-test-due,
      last-maintenance: (get last-maintenance well),
      last-quality-test: (get last-quality-test well),
      total-maintenance-visits: (get total-maintenance-visits well),
      total-quality-tests: (get total-quality-tests well)
    })
  )
)

(define-read-only (is-technician-authorized (well-id uint) (technician principal))
  (ok (default-to false (map-get? well-authorized-technicians { well-id: well-id, technician: technician })))
)

(define-read-only (get-maintenance-interval)
  (ok (var-get maintenance-interval-days))
)

(define-read-only (get-quality-test-interval)
  (ok (var-get quality-test-interval-days))
)

(define-read-only (get-total-wells)
  (ok (var-get well-id-nonce))
)

(define-read-only (get-total-maintenance-visits)
  (ok (var-get maintenance-id-nonce))
)

(define-read-only (get-total-quality-reports)
  (ok (var-get quality-report-id-nonce))
)

;; Private functions

(define-private (is-operator-or-admin (user principal))
  (let
    (
      (user-role-data (map-get? user-roles user))
    )
    (match user-role-data
      role-data (and 
        (get is-active role-data)
        (or 
          (is-eq (get role role-data) role-operator)
          (is-eq (get role role-data) role-admin)
        )
      )
      false
    )
  )
)

(define-private (is-technician (user principal))
  (let
    (
      (user-role-data (map-get? user-roles user))
    )
    (match user-role-data
      role-data (and 
        (get is-active role-data)
        (or
          (is-eq (get role role-data) role-technician)
          (is-eq (get role role-data) role-admin)
        )
      )
      false
    )
  )
)

(define-private (is-inspector-or-admin (user principal))
  (let
    (
      (user-role-data (map-get? user-roles user))
    )
    (match user-role-data
      role-data (and 
        (get is-active role-data)
        (or 
          (is-eq (get role role-data) role-inspector)
          (is-eq (get role role-data) role-admin)
        )
      )
      false
    )
  )
)

(define-private (is-admin (user principal))
  (let
    (
      (user-role-data (map-get? user-roles user))
    )
    (match user-role-data
      role-data (and 
        (get is-active role-data)
        (is-eq (get role role-data) role-admin)
      )
      false
    )
  )
)

(define-private (is-well-owner (well-id uint) (user principal))
  (let
    (
      (well (map-get? wells well-id))
    )
    (match well
      well-data (or
        (is-eq (get owner well-data) user)
        (is-admin user)
      )
      false
    )
  )
)

;; title: water-well-maintenance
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

