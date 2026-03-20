;; ArcLine - Sports Equipment Authenticity and Performance Certification
;; Tracks materials composition, stress testing results, and athlete endorsement provenance
;; for sports equipment items registered on-chain.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-ALREADY-REGISTERED     (err u101))
(define-constant ERR-EQUIPMENT-NOT-FOUND    (err u102))
(define-constant ERR-INVALID-STATUS         (err u103))
(define-constant ERR-ALREADY-CERTIFIED      (err u104))
(define-constant ERR-NOT-CERTIFIED          (err u105))
(define-constant ERR-INVALID-RATING         (err u106))
(define-constant ERR-INVALID-INPUT          (err u107))
(define-constant ERR-CERTIFIER-NOT-FOUND    (err u108))
(define-constant ERR-ATHLETE-NOT-FOUND      (err u109))
(define-constant ERR-ENDORSEMENT-NOT-FOUND  (err u110))
(define-constant ERR-ALREADY-ENDORSED       (err u111))
(define-constant ERR-EQUIPMENT-REVOKED      (err u112))
(define-constant ERR-CERTIFIER-INACTIVE     (err u113))

;; Equipment status codes
(define-constant STATUS-PENDING   u0)
(define-constant STATUS-CERTIFIED u1)
(define-constant STATUS-REVOKED   u2)
(define-constant STATUS-RECALLED  u3)

;; Max values for validation
(define-constant MAX-RATING u100)
(define-constant MAX-STRESS-CYCLES u1000000)

;; ============================================================
;; DATA VARIABLES
;; ============================================================

(define-data-var equipment-count   uint u0)
(define-data-var certifier-count   uint u0)
(define-data-var athlete-count     uint u0)
(define-data-var endorsement-count uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Core equipment record
(define-map equipment
  { equipment-id: uint }
  {
    serial-number:    (string-ascii 64),
    product-name:     (string-ascii 128),
    manufacturer:     principal,
    category:         (string-ascii 32),
    ;; Materials composition e.g. "carbon-fiber:60,titanium:25,polymer:15"
    materials:        (string-ascii 256),
    manufacture-date: uint,   ;; block height at manufacture (caller-supplied)
    status:           uint,   ;; STATUS-* constant
    registered-at:    uint    ;; stacks-block-height when registered
  }
)

;; Track serial numbers to prevent duplicate registrations
(define-map serial-to-equipment-id
  { serial-number: (string-ascii 64) }
  { equipment-id: uint }
)

;; Stress test certification record
(define-map stress-certifications
  { equipment-id: uint }
  {
    certifier-id:     uint,
    test-standard:    (string-ascii 64),  ;; e.g. "ISO-9001", "ASTM-F2040"
    cycles-tested:    uint,               ;; number of stress cycles performed
    max-load-kg:      uint,               ;; maximum load tested in kg
    temp-min-celsius: int,                ;; min temperature during testing (signed)
    temp-max-celsius: int,                ;; max temperature during testing (signed)
    pass-rating:      uint,               ;; 0-100 composite pass score
    notes:            (string-ascii 256),
    certified-at:     uint                ;; stacks-block-height
  }
)

;; Approved certifiers (labs / testing organizations)
(define-map certifiers
  { certifier-id: uint }
  {
    certifier-name: (string-ascii 128),
    certifier-addr: principal,
    accreditation:  (string-ascii 64),   ;; accreditation body reference
    active:         bool,
    registered-at:  uint
  }
)

;; Reverse lookup: principal -> certifier-id
(define-map principal-to-certifier
  { addr: principal }
  { certifier-id: uint }
)

;; Registered athletes / endorsers
(define-map athletes
  { athlete-id: uint }
  {
    athlete-name:  (string-ascii 128),
    athlete-addr:  principal,
    sport:         (string-ascii 64),
    active:        bool,
    registered-at: uint
  }
)

;; Reverse lookup: principal -> athlete-id
(define-map principal-to-athlete
  { addr: principal }
  { athlete-id: uint }
)

;; Athlete endorsement records - links an athlete to a specific equipment item
(define-map endorsements
  { endorsement-id: uint }
  {
    equipment-id:     uint,
    athlete-id:       uint,
    performance-note: (string-ascii 256),  ;; athlete personal performance statement
    start-block:      uint,               ;; endorsement start block
    end-block:        uint,               ;; 0 = open-ended
    active:           bool,
    created-at:       uint
  }
)

;; Prevent duplicate athlete-equipment endorsements
(define-map athlete-equipment-endorsement
  { athlete-id: uint, equipment-id: uint }
  { endorsement-id: uint }
)

;; Track all endorsements made by a given athlete
(define-map athlete-endorsement-index
  { athlete-id: uint, index: uint }
  { endorsement-id: uint }
)

(define-map athlete-endorsement-count
  { athlete-id: uint }
  { count: uint }
)

;; Track all endorsements received by a given equipment item
(define-map equipment-endorsement-index
  { equipment-id: uint, index: uint }
  { endorsement-id: uint }
)

(define-map equipment-endorsement-count
  { equipment-id: uint }
  { count: uint }
)

;; Audit log for status changes
(define-map equipment-status-log
  { equipment-id: uint, entry: uint }
  {
    old-status: uint,
    new-status: uint,
    changed-by: principal,
    reason:     (string-ascii 128),
    changed-at: uint
  }
)

(define-map equipment-status-log-count
  { equipment-id: uint }
  { count: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (certifier-exists (certifier-id uint))
  (is-some (map-get? certifiers { certifier-id: certifier-id }))
)

(define-private (athlete-exists (athlete-id uint))
  (is-some (map-get? athletes { athlete-id: athlete-id }))
)

(define-private (equipment-exists (equipment-id uint))
  (is-some (map-get? equipment { equipment-id: equipment-id }))
)

(define-private (get-equipment-status (equipment-id uint))
  (default-to STATUS-PENDING
    (get status (map-get? equipment { equipment-id: equipment-id }))
  )
)

(define-private (append-status-log
  (equipment-id uint)
  (old-status   uint)
  (new-status   uint)
  (reason       (string-ascii 128))
)
  (let (
    (current-count
      (default-to u0
        (get count (map-get? equipment-status-log-count { equipment-id: equipment-id }))
      )
    )
  )
    (map-set equipment-status-log
      { equipment-id: equipment-id, entry: current-count }
      {
        old-status: old-status,
        new-status: new-status,
        changed-by: tx-sender,
        reason:     reason,
        changed-at: stacks-block-height
      }
    )
    (map-set equipment-status-log-count
      { equipment-id: equipment-id }
      { count: (+ current-count u1) }
    )
  )
)

;; ============================================================
;; CERTIFIER MANAGEMENT
;; ============================================================

;; Contract owner registers a new testing / certification laboratory
(define-public (register-certifier
  (certifier-name (string-ascii 128))
  (certifier-addr principal)
  (accreditation  (string-ascii 64))
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-none (map-get? principal-to-certifier { addr: certifier-addr })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len certifier-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len accreditation) u0)  ERR-INVALID-INPUT)
    (let ((new-id (+ (var-get certifier-count) u1)))
      (map-set certifiers
        { certifier-id: new-id }
        {
          certifier-name: certifier-name,
          certifier-addr: certifier-addr,
          accreditation:  accreditation,
          active:         true,
          registered-at:  stacks-block-height
        }
      )
      (map-set principal-to-certifier
        { addr: certifier-addr }
        { certifier-id: new-id }
      )
      (var-set certifier-count new-id)
      (ok new-id)
    )
  )
)

;; Contract owner activates or deactivates a certifier
(define-public (set-certifier-active (certifier-id uint) (active bool))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (certifier-exists certifier-id) ERR-CERTIFIER-NOT-FOUND)
    (let ((rec (unwrap-panic (map-get? certifiers { certifier-id: certifier-id }))))
      (map-set certifiers
        { certifier-id: certifier-id }
        (merge rec { active: active })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; ATHLETE MANAGEMENT
;; ============================================================

;; Any principal can self-register as an athlete
(define-public (register-athlete
  (athlete-name (string-ascii 128))
  (sport        (string-ascii 64))
)
  (begin
    (asserts! (is-none (map-get? principal-to-athlete { addr: tx-sender })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len athlete-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len sport) u0)        ERR-INVALID-INPUT)
    (let ((new-id (+ (var-get athlete-count) u1)))
      (map-set athletes
        { athlete-id: new-id }
        {
          athlete-name:  athlete-name,
          athlete-addr:  tx-sender,
          sport:         sport,
          active:        true,
          registered-at: stacks-block-height
        }
      )
      (map-set principal-to-athlete
        { addr: tx-sender }
        { athlete-id: new-id }
      )
      (var-set athlete-count new-id)
      (ok new-id)
    )
  )
)

;; Contract owner or the athlete themselves may toggle active status
(define-public (set-athlete-active (athlete-id uint) (active bool))
  (begin
    (asserts! (athlete-exists athlete-id) ERR-ATHLETE-NOT-FOUND)
    (let ((rec (unwrap-panic (map-get? athletes { athlete-id: athlete-id }))))
      (asserts!
        (or (is-contract-owner) (is-eq tx-sender (get athlete-addr rec)))
        ERR-NOT-AUTHORIZED
      )
      (map-set athletes
        { athlete-id: athlete-id }
        (merge rec { active: active })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; EQUIPMENT REGISTRATION
;; ============================================================

;; Any manufacturer principal registers a new piece of sports equipment
(define-public (register-equipment
  (serial-number    (string-ascii 64))
  (product-name     (string-ascii 128))
  (category         (string-ascii 32))
  (materials        (string-ascii 256))
  (manufacture-date uint)
)
  (begin
    (asserts! (is-none (map-get? serial-to-equipment-id { serial-number: serial-number })) ERR-ALREADY-REGISTERED)
    (asserts! (> (len serial-number) u0) ERR-INVALID-INPUT)
    (asserts! (> (len product-name) u0)  ERR-INVALID-INPUT)
    (asserts! (> (len category) u0)      ERR-INVALID-INPUT)
    (asserts! (> (len materials) u0)     ERR-INVALID-INPUT)
    (let ((new-id (+ (var-get equipment-count) u1)))
      (map-set equipment
        { equipment-id: new-id }
        {
          serial-number:    serial-number,
          product-name:     product-name,
          manufacturer:     tx-sender,
          category:         category,
          materials:        materials,
          manufacture-date: manufacture-date,
          status:           STATUS-PENDING,
          registered-at:    stacks-block-height
        }
      )
      (map-set serial-to-equipment-id
        { serial-number: serial-number }
        { equipment-id: new-id }
      )
      (var-set equipment-count new-id)
      (ok new-id)
    )
  )
)

;; Manufacturer may update materials info while equipment is still PENDING
(define-public (update-materials (equipment-id uint) (materials (string-ascii 256)))
  (begin
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len materials) u0) ERR-INVALID-INPUT)
    (let ((rec (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))))
      (asserts! (is-eq tx-sender (get manufacturer rec)) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status rec) STATUS-PENDING)  ERR-INVALID-STATUS)
      (map-set equipment
        { equipment-id: equipment-id }
        (merge rec { materials: materials })
      )
      (ok true)
    )
  )
)

;; ============================================================
;; STRESS TEST CERTIFICATION
;; ============================================================

;; A registered active certifier submits stress test results
(define-public (submit-stress-certification
  (equipment-id     uint)
  (test-standard    (string-ascii 64))
  (cycles-tested    uint)
  (max-load-kg      uint)
  (temp-min-celsius int)
  (temp-max-celsius int)
  (pass-rating      uint)
  (notes            (string-ascii 256))
)
  (begin
    ;; Caller must be a registered certifier
    (asserts!
      (is-some (map-get? principal-to-certifier { addr: tx-sender }))
      ERR-NOT-AUTHORIZED
    )
    (let (
      (certifier-id
        (get certifier-id
          (unwrap-panic (map-get? principal-to-certifier { addr: tx-sender }))
        )
      )
    )
      (let ((certifier-rec (unwrap-panic (map-get? certifiers { certifier-id: certifier-id }))))
        (asserts! (get active certifier-rec) ERR-CERTIFIER-INACTIVE)
        (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
        ;; Prevent re-certification without an explicit owner override
        (asserts!
          (is-none (map-get? stress-certifications { equipment-id: equipment-id }))
          ERR-ALREADY-CERTIFIED
        )
        ;; Input validation
        (asserts! (> (len test-standard) u0)              ERR-INVALID-INPUT)
        (asserts! (<= cycles-tested MAX-STRESS-CYCLES)    ERR-INVALID-INPUT)
        (asserts! (<= pass-rating MAX-RATING)              ERR-INVALID-RATING)
        (asserts! (< temp-min-celsius temp-max-celsius)   ERR-INVALID-INPUT)

        (let ((eq-rec (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))))
          (asserts! (not (is-eq (get status eq-rec) STATUS-REVOKED))  ERR-EQUIPMENT-REVOKED)
          (asserts! (not (is-eq (get status eq-rec) STATUS-RECALLED)) ERR-EQUIPMENT-REVOKED)

          ;; Store certification
          (map-set stress-certifications
            { equipment-id: equipment-id }
            {
              certifier-id:     certifier-id,
              test-standard:    test-standard,
              cycles-tested:    cycles-tested,
              max-load-kg:      max-load-kg,
              temp-min-celsius: temp-min-celsius,
              temp-max-celsius: temp-max-celsius,
              pass-rating:      pass-rating,
              notes:            notes,
              certified-at:     stacks-block-height
            }
          )

          ;; Promote equipment to CERTIFIED
          (let ((old-status (get status eq-rec)))
            (map-set equipment
              { equipment-id: equipment-id }
              (merge eq-rec { status: STATUS-CERTIFIED })
            )
            (append-status-log equipment-id old-status STATUS-CERTIFIED "stress-certification-passed")
          )

          (ok certifier-id)
        )
      )
    )
  )
)

;; Contract owner can override / replace a certification (e.g. after re-testing)
(define-public (override-stress-certification
  (equipment-id     uint)
  (test-standard    (string-ascii 64))
  (cycles-tested    uint)
  (max-load-kg      uint)
  (temp-min-celsius int)
  (temp-max-celsius int)
  (pass-rating      uint)
  (notes            (string-ascii 256))
)
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len test-standard) u0)            ERR-INVALID-INPUT)
    (asserts! (<= cycles-tested MAX-STRESS-CYCLES)  ERR-INVALID-INPUT)
    (asserts! (<= pass-rating MAX-RATING)            ERR-INVALID-RATING)
    (asserts! (< temp-min-celsius temp-max-celsius) ERR-INVALID-INPUT)
    ;; certifier-id u0 signals an owner-level override
    (map-set stress-certifications
      { equipment-id: equipment-id }
      {
        certifier-id:     u0,
        test-standard:    test-standard,
        cycles-tested:    cycles-tested,
        max-load-kg:      max-load-kg,
        temp-min-celsius: temp-min-celsius,
        temp-max-celsius: temp-max-celsius,
        pass-rating:      pass-rating,
        notes:            notes,
        certified-at:     stacks-block-height
      }
    )
    (ok true)
  )
)

;; ============================================================
;; EQUIPMENT STATUS MANAGEMENT
;; ============================================================

;; Contract owner revokes a certified item (e.g. safety issue discovered)
(define-public (revoke-equipment (equipment-id uint) (reason (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len reason) u0) ERR-INVALID-INPUT)
    (let ((rec (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))))
      (let ((old-status (get status rec)))
        (map-set equipment
          { equipment-id: equipment-id }
          (merge rec { status: STATUS-REVOKED })
        )
        (append-status-log equipment-id old-status STATUS-REVOKED reason)
        (ok true)
      )
    )
  )
)

;; Contract owner issues a product recall
(define-public (recall-equipment (equipment-id uint) (reason (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len reason) u0) ERR-INVALID-INPUT)
    (let ((rec (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))))
      (let ((old-status (get status rec)))
        (map-set equipment
          { equipment-id: equipment-id }
          (merge rec { status: STATUS-RECALLED })
        )
        (append-status-log equipment-id old-status STATUS-RECALLED reason)
        (ok true)
      )
    )
  )
)

;; Contract owner restores a revoked / recalled item back to CERTIFIED
(define-public (restore-equipment (equipment-id uint) (reason (string-ascii 128)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len reason) u0) ERR-INVALID-INPUT)
    ;; A stress certification must already exist before restoration
    (asserts!
      (is-some (map-get? stress-certifications { equipment-id: equipment-id }))
      ERR-NOT-CERTIFIED
    )
    (let ((rec (unwrap-panic (map-get? equipment { equipment-id: equipment-id }))))
      (asserts!
        (or
          (is-eq (get status rec) STATUS-REVOKED)
          (is-eq (get status rec) STATUS-RECALLED)
        )
        ERR-INVALID-STATUS
      )
      (let ((old-status (get status rec)))
        (map-set equipment
          { equipment-id: equipment-id }
          (merge rec { status: STATUS-CERTIFIED })
        )
        (append-status-log equipment-id old-status STATUS-CERTIFIED reason)
        (ok true)
      )
    )
  )
)

;; ============================================================
;; ATHLETE ENDORSEMENTS
;; ============================================================

;; An active registered athlete endorses a certified piece of equipment
(define-public (endorse-equipment
  (equipment-id     uint)
  (performance-note (string-ascii 256))
  (end-block        uint)             ;; pass u0 for open-ended endorsement
)
  (begin
    (asserts! (equipment-exists equipment-id) ERR-EQUIPMENT-NOT-FOUND)
    (asserts! (> (len performance-note) u0)  ERR-INVALID-INPUT)
    ;; Caller must be a registered athlete
    (asserts!
      (is-some (map-get? principal-to-athlete { addr: tx-sender }))
      ERR-NOT-AUTHORIZED
    )
    (let (
      (athlete-id
        (get athlete-id
          (unwrap-panic (map-get? principal-to-athlete { addr: tx-sender }))
        )
      )
    )
      (let (
        (athlete-rec (unwrap-panic (map-get? athletes { athlete-id: athlete-id })))
        (eq-rec      (unwrap-panic (map-get? equipment { equipment-id: equipment-id })))
      )
        (asserts! (get active athlete-rec) ERR-NOT-AUTHORIZED)
        ;; Equipment must be certified and not revoked / recalled
        (asserts! (is-eq (get status eq-rec) STATUS-CERTIFIED) ERR-NOT-CERTIFIED)
        ;; No duplicate endorsement from same athlete for same equipment
        (asserts!
          (is-none
            (map-get? athlete-equipment-endorsement
              { athlete-id: athlete-id, equipment-id: equipment-id }
            )
          )
          ERR-ALREADY-ENDORSED
        )
        ;; If non-zero end-block, it must be in the future
        (asserts!
          (or (is-eq end-block u0) (> end-block stacks-block-height))
          ERR-INVALID-INPUT
        )

        (let ((new-id (+ (var-get endorsement-count) u1)))

          ;; Store endorsement
          (map-set endorsements
            { endorsement-id: new-id }
            {
              equipment-id:     equipment-id,
              athlete-id:       athlete-id,
              performance-note: performance-note,
              start-block:      stacks-block-height,
              end-block:        end-block,
              active:           true,
              created-at:       stacks-block-height
            }
          )

          ;; Dedup guard
          (map-set athlete-equipment-endorsement
            { athlete-id: athlete-id, equipment-id: equipment-id }
            { endorsement-id: new-id }
          )

          ;; Athlete endorsement list
          (let (
            (a-count
              (default-to u0
                (get count (map-get? athlete-endorsement-count { athlete-id: athlete-id }))
              )
            )
          )
            (map-set athlete-endorsement-index
              { athlete-id: athlete-id, index: a-count }
              { endorsement-id: new-id }
            )
            (map-set athlete-endorsement-count
              { athlete-id: athlete-id }
              { count: (+ a-count u1) }
            )
          )

          ;; Equipment endorsement list
          (let (
            (e-count
              (default-to u0
                (get count (map-get? equipment-endorsement-count { equipment-id: equipment-id }))
              )
            )
          )
            (map-set equipment-endorsement-index
              { equipment-id: equipment-id, index: e-count }
              { endorsement-id: new-id }
            )
            (map-set equipment-endorsement-count
              { equipment-id: equipment-id }
              { count: (+ e-count u1) }
            )
          )

          (var-set endorsement-count new-id)
          (ok new-id)
        )
      )
    )
  )
)

;; Athlete or contract owner may revoke an endorsement
(define-public (revoke-endorsement (endorsement-id uint) (reason (string-ascii 128)))
  (begin
    (asserts!
      (is-some (map-get? endorsements { endorsement-id: endorsement-id }))
      ERR-ENDORSEMENT-NOT-FOUND
    )
    (asserts! (> (len reason) u0) ERR-INVALID-INPUT)
    (let ((end-rec (unwrap-panic (map-get? endorsements { endorsement-id: endorsement-id }))))
      (let (
        (athlete-rec
          (unwrap-panic (map-get? athletes { athlete-id: (get athlete-id end-rec) }))
        )
      )
        (asserts!
          (or
            (is-contract-owner)
            (is-eq tx-sender (get athlete-addr athlete-rec))
          )
          ERR-NOT-AUTHORIZED
        )
        (map-set endorsements
          { endorsement-id: endorsement-id }
          (merge end-rec { active: false })
        )
        (ok true)
      )
    )
  )
)

;; ============================================================
;; READ-ONLY QUERIES
;; ============================================================

(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-equipment-by-serial (serial-number (string-ascii 64)))
  (match (map-get? serial-to-equipment-id { serial-number: serial-number })
    entry (map-get? equipment { equipment-id: (get equipment-id entry) })
    none
  )
)

(define-read-only (get-stress-certification (equipment-id uint))
  (map-get? stress-certifications { equipment-id: equipment-id })
)

(define-read-only (get-certifier (certifier-id uint))
  (map-get? certifiers { certifier-id: certifier-id })
)

(define-read-only (get-certifier-by-address (addr principal))
  (match (map-get? principal-to-certifier { addr: addr })
    entry (map-get? certifiers { certifier-id: (get certifier-id entry) })
    none
  )
)

(define-read-only (get-athlete (athlete-id uint))
  (map-get? athletes { athlete-id: athlete-id })
)

(define-read-only (get-athlete-by-address (addr principal))
  (match (map-get? principal-to-athlete { addr: addr })
    entry (map-get? athletes { athlete-id: (get athlete-id entry) })
    none
  )
)

(define-read-only (get-endorsement (endorsement-id uint))
  (map-get? endorsements { endorsement-id: endorsement-id })
)

(define-read-only (get-endorsement-by-athlete-equipment
  (athlete-id   uint)
  (equipment-id uint)
)
  (match
    (map-get? athlete-equipment-endorsement
      { athlete-id: athlete-id, equipment-id: equipment-id }
    )
    entry (map-get? endorsements { endorsement-id: (get endorsement-id entry) })
    none
  )
)

(define-read-only (get-athlete-endorsement-count (athlete-id uint))
  (default-to u0
    (get count (map-get? athlete-endorsement-count { athlete-id: athlete-id }))
  )
)

(define-read-only (get-athlete-endorsement-at-index (athlete-id uint) (index uint))
  (match
    (map-get? athlete-endorsement-index { athlete-id: athlete-id, index: index })
    entry (map-get? endorsements { endorsement-id: (get endorsement-id entry) })
    none
  )
)

(define-read-only (get-equipment-endorsement-count (equipment-id uint))
  (default-to u0
    (get count (map-get? equipment-endorsement-count { equipment-id: equipment-id }))
  )
)

(define-read-only (get-equipment-endorsement-at-index (equipment-id uint) (index uint))
  (match
    (map-get? equipment-endorsement-index { equipment-id: equipment-id, index: index })
    entry (map-get? endorsements { endorsement-id: (get endorsement-id entry) })
    none
  )
)

(define-read-only (get-status-log-count (equipment-id uint))
  (default-to u0
    (get count (map-get? equipment-status-log-count { equipment-id: equipment-id }))
  )
)

(define-read-only (get-status-log-entry (equipment-id uint) (entry uint))
  (map-get? equipment-status-log { equipment-id: equipment-id, entry: entry })
)

(define-read-only (is-equipment-certified (equipment-id uint))
  (and
    (equipment-exists equipment-id)
    (is-eq (get-equipment-status equipment-id) STATUS-CERTIFIED)
  )
)

(define-read-only (get-total-equipment)
  (var-get equipment-count)
)

(define-read-only (get-total-certifiers)
  (var-get certifier-count)
)

(define-read-only (get-total-athletes)
  (var-get athlete-count)
)

(define-read-only (get-total-endorsements)
  (var-get endorsement-count)
)

;; Full provenance bundle: equipment + certification + endorsement count
(define-read-only (get-provenance-summary (equipment-id uint))
  (if (not (equipment-exists equipment-id))
    none
    (some {
      equipment:         (map-get? equipment { equipment-id: equipment-id }),
      stress-cert:       (map-get? stress-certifications { equipment-id: equipment-id }),
      endorsement-count: (get-equipment-endorsement-count equipment-id),
      is-certified:      (is-equipment-certified equipment-id)
    })
  )
)
