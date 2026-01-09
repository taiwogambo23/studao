;; StuDAO: Student DAO Governance Contract
;; ------------------------------------------------------------
;; Purpose: A simple, democratic governance contract for student-led
;;          projects. Members can register, propose, vote, finalize,
;;          and mark proposals executed. No cross-contract calls.
;;
;; Notes:
;; - No traits and no cross-contract calls are used.
;; - One-member-one-vote; Yes/No choices only.
;; - Quorum and pass-threshold are percentages (0-100).
;; - All arithmetic is integer and conservative.
;; - Clean, simple, logically correct, with explicit state transitions.
;; ------------------------------------------------------------


;; ------------------------------------------------------------
;; Errors (unsigned codes for easy matching)
;; ------------------------------------------------------------
(define-constant ERR-NOT-A-MEMBER u100)
(define-constant ERR-NOT-ACTIVE u101)
(define-constant ERR-NOT-AUTHORIZED u102)
(define-constant ERR-ALREADY-VOTED u103)
(define-constant ERR-PROPOSAL-NOT-FOUND u104)
(define-constant ERR-VOTING-CLOSED u105)
(define-constant ERR-VOTING-NOT-STARTED u106)
(define-constant ERR-INVALID-PARAMS u107)
(define-constant ERR-ALREADY-FINALIZED u108)
(define-constant ERR-NOT-FINALIZED u109)
(define-constant ERR-NOT-PASSED u110)
(define-constant ERR-ALREADY-EXECUTED u111)
(define-constant ERR-CANCEL-CONDITIONS u112)
(define-constant ERR-ADMIN-NOT-SET u113)
(define-constant ERR-ADMIN-ALREADY-SET u114)

;; ------------------------------------------------------------
;; Data definitions
;; ------------------------------------------------------------

;; Admin is optional to allow first-time initialization by deployer/user
(define-data-var admin (optional principal) none)

;; Open enrollment switch (if true, any principal can self-register)
(define-data-var open-enrollment bool true)

;; Percent parameters: 0..100 inclusive
(define-data-var quorum-pct uint u20)             ;; default 20%
(define-data-var pass-threshold-pct uint u50)     ;; default 50%

;; Voting period (in blocks)
(define-data-var voting-period uint u144)         ;; default 144 blocks

;; Members and counts
(define-map members principal bool)               ;; active membership flag
(define-data-var members-count uint u0)

;; Proposals
(define-data-var next-proposal-id uint u1)

(define-map proposals uint
  {
    proposer: principal,
    title: (string-utf8 128),
    description: (string-utf8 1024),
    budget: uint,
    start-height: uint,
    end-height: uint,
    yes: uint,
    no: uint,
    finalized: bool,
    passed: bool,
    executed: bool,
    cancelled: bool
  }
)

;; Votes keyed by {prop-id, voter}
(define-map votes { prop-id: uint, voter: principal } bool) ;; true = yes, false = no

;; ------------------------------------------------------------
;; Utility helpers (read-only)
;; ------------------------------------------------------------

(define-read-only (is-admin (who principal))
  (match (var-get admin)
    admin-opt (is-eq admin-opt who)
    false
  )
)

(define-read-only (admin-set?)
  (is-some (var-get admin))
)

(define-read-only (is-member (who principal))
  (default-to false (map-get? members who))
)


(define-read-only (u-min (a uint) (b uint))
  (if (< a b) a b)
)

(define-read-only (u-max (a uint) (b uint))
  (if (> a b) a b)
)

;; floor((x * p) / 100)
(define-read-only (percent-of (x uint) (p uint))
  (/ (* x p) u100)
)

;; yes * 100 >= total * threshold
(define-read-only (meets-threshold (yes uint) (total uint) (threshold uint))
  (if (is-eq total u0)
      false
      (>= (* yes u100) (* total threshold))
  )
)

;; turnout >= floor(members * quorumPct / 100)
(define-read-only (meets-quorum (turnout uint) (members-total uint) (quorum uint))
  (>= turnout (percent-of members-total quorum))
)

(define-read-only (require-admin-ro (sender principal))
  (begin
    (asserts! (admin-set?) (err ERR-ADMIN-NOT-SET))
    (asserts! (is-admin sender) (err ERR-NOT-AUTHORIZED))
    (ok true)
  )
)

(define-read-only (proposal-exists (id uint))
  (is-some (map-get? proposals id))
)

;; ------------------------------------------------------------
;; Admin and configuration (public)
;; ------------------------------------------------------------

(define-public (initialize-admin)
  (begin
    (asserts! (not (admin-set?)) (err ERR-ADMIN-ALREADY-SET))
    (var-set admin (some tx-sender))
    (ok (some tx-sender))
  )
)

(define-public (set-open-enrollment (open bool))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (var-set open-enrollment open)
    (ok open)
  )
)

(define-public (set-quorum-pct (pct uint))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (asserts! (<= pct u100) (err ERR-INVALID-PARAMS))
    (var-set quorum-pct pct)
    (ok pct)
  )
)

(define-public (set-pass-threshold-pct (pct uint))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (asserts! (<= pct u100) (err ERR-INVALID-PARAMS))
    (var-set pass-threshold-pct pct)
    (ok pct)
  )
)

(define-public (set-voting-period (blocks uint))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (asserts! (> blocks u0) (err ERR-INVALID-PARAMS))
    (var-set voting-period blocks)
    (ok blocks)
  )
)

(define-public (add-member (who principal))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (let ((already (is-member who)))
      (if already
          (ok true)
          (begin
            (map-set members who true)
            (var-set members-count (+ (var-get members-count) u1))
            (ok true)
          )
      )
    )
  )
)

(define-public (remove-member (who principal))
  (begin
    (unwrap! (require-admin-ro tx-sender) (err u0))
    (let ((was (is-member who)))
      (if was
          (begin
            (map-set members who false)
            (var-set members-count (if (> (var-get members-count) u0) (- (var-get members-count) u1) u0))
            (ok true)
          )
          (ok true)
      )
    )
  )
)

;; ------------------------------------------------------------
;; Membership (public)
;; ------------------------------------------------------------

(define-public (register-self)
  (begin
    (asserts! (var-get open-enrollment) (err ERR-NOT-AUTHORIZED))
    (let ((already (is-member tx-sender)))
      (if already
          (ok true)
          (begin
            (map-set members tx-sender true)
            (var-set members-count (+ (var-get members-count) u1))
            (ok true)
          )
      )
    )
  )
)

;; ------------------------------------------------------------
;; Proposals (public)
;; ------------------------------------------------------------

(define-public (propose
  (title (string-utf8 128))
  (description (string-utf8 1024))
  (budget uint))
  (begin
    (asserts! (is-member tx-sender) (err ERR-NOT-A-MEMBER))
    (let ((pid (var-get next-proposal-id)))
      (map-set proposals pid {
        proposer: tx-sender,
        title: title,
        description: description,
        budget: budget,
        start-height: u0,
        end-height: u0,
        yes: u0,
        no: u0,
        finalized: false,
        passed: false,
        executed: false,
        cancelled: false
      })
      (var-set next-proposal-id (+ pid u1))
      (ok pid)
    )
  )
)

(define-public (cancel (id uint))
  (begin
    (let ((p (map-get? proposals id)))
      (match p
        prop
        (begin
          (asserts! (is-eq (get proposer prop) tx-sender) (err ERR-NOT-AUTHORIZED))
          (asserts! (not (get finalized prop)) (err ERR-CANCEL-CONDITIONS))
          (asserts! (not (get cancelled prop)) (err ERR-CANCEL-CONDITIONS))
          (asserts! (and (is-eq (get yes prop) u0) (is-eq (get no prop) u0)) (err ERR-CANCEL-CONDITIONS))
          (map-set proposals id (merge prop { cancelled: true }))
          (ok true)
        )
        (err ERR-PROPOSAL-NOT-FOUND)
      )
    )
  )
)

(define-public (vote (id uint) (support bool))
  (begin
    (asserts! (is-member tx-sender) (err ERR-NOT-A-MEMBER))
    (let (
      (p (map-get? proposals id))
    )
      (match p
        prop
        (let (
          (start (get start-height prop))
          (end (get end-height prop))
          (final (get finalized prop))
          (cancelled (get cancelled prop))
        )
          (begin
            (asserts! (not cancelled) (err ERR-VOTING-CLOSED))
            (asserts! (not final) (err ERR-VOTING-CLOSED))
            (asserts! (is-none (map-get? votes { prop-id: id, voter: tx-sender })) (err ERR-ALREADY-VOTED))
            (map-set votes { prop-id: id, voter: tx-sender } support)
            (if support
              (map-set proposals id (merge prop { yes: (+ (get yes prop) u1) }))
              (map-set proposals id (merge prop { no: (+ (get no prop) u1) }))
            )
            (ok true)
          )
        )
        (err ERR-PROPOSAL-NOT-FOUND)
      )
    )
  )
)

(define-public (finalize (id uint))
  (begin
    (let ((p (map-get? proposals id)))
      (match p
        prop
        (let (
          (end (get end-height prop))
          (final (get finalized prop))
          (cancelled (get cancelled prop))
          (yes (get yes prop))
          (no (get no prop))
          (members-total (var-get members-count))
          (quorum (var-get quorum-pct))
          (threshold (var-get pass-threshold-pct))
        )
          (begin
            (asserts! (not cancelled) (err ERR-ALREADY-FINALIZED))
            (asserts! (not final) (err ERR-ALREADY-FINALIZED))
            (let ((turnout (+ yes no)))
              (let ((q-ok (meets-quorum turnout members-total quorum))
                    (t-ok (meets-threshold yes turnout threshold)))
                (let ((passed (and q-ok t-ok)))
                  (map-set proposals id (merge prop {
                    finalized: true,
                    passed: passed
                  }))
                  (ok passed)
                )
              )
            )
          )
        )
        (err ERR-PROPOSAL-NOT-FOUND)
      )
    )
  )
)

(define-public (execute (id uint))
  (begin
    (let ((p (map-get? proposals id)))
      (match p
        prop
        (let ((final (get finalized prop))
              (passed (get passed prop))
              (executed (get executed prop))
              (cancelled (get cancelled prop)))
          (begin
            (asserts! (not cancelled) (err ERR-ALREADY-EXECUTED))
            (asserts! final (err ERR-NOT-FINALIZED))
            (asserts! passed (err ERR-NOT-PASSED))
            (asserts! (not executed) (err ERR-ALREADY-EXECUTED))
            (map-set proposals id (merge prop { executed: true }))
            (ok true)
          )
        )
        (err ERR-PROPOSAL-NOT-FOUND)
      )
    )
  )
)

;; ------------------------------------------------------------
;; Read-only views
;; ------------------------------------------------------------

(define-read-only (get-admin)
  (ok (var-get admin))
)

(define-read-only (get-open-enrollment)
  (ok (var-get open-enrollment))
)

(define-read-only (get-params)
  (ok {
    quorum-pct: (var-get quorum-pct),
    pass-threshold-pct: (var-get pass-threshold-pct),
    voting-period: (var-get voting-period)
  })
)

(define-read-only (get-members-count)
  (ok (var-get members-count))
)

(define-read-only (is-member-tx)
  (ok (is-member tx-sender))
)

(define-read-only (get-member (who principal))
  (ok (is-member who))
)

(define-read-only (get-proposal (id uint))
  (ok (map-get? proposals id))
)

(define-read-only (get-vote (id uint) (who principal))
  (ok (map-get? votes { prop-id: id, voter: who }))
)

(define-read-only (get-next-proposal-id)
  (ok (var-get next-proposal-id))
)

;; ------------------------------------------------------------
;; Additional safety and introspection utilities
;; ------------------------------------------------------------

(define-read-only (can-vote (id uint) (who principal))
  (let ((p (map-get? proposals id)))
    (match p
      prop
      (and (is-member who)
           (is-none (map-get? votes { prop-id: id, voter: who }))
           (not (get finalized prop))
           (not (get cancelled prop)))
      false
    )
  )
)

(define-read-only (outcome (id uint))
  (let ((p (map-get? proposals id)))
    (match p
      prop
      (let ((final (get finalized prop)))
        (if (not final)
            (some "pending" )
            (if (get cancelled prop)
                (some "cancelled")
                (if (get passed prop)
                    (if (get executed prop)
                        (some "executed")
                        (some "passed")
                    )
                    (some "rejected")
                )
            )
        )
      )
      none
    )
  )
)

;; ------------------------------------------------------------
;; End of contract
;; ------------------------------------------------------------
