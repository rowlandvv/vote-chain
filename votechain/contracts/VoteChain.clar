;; Vote Chain - Quadratic Voting Governance Protocol

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-unauthorized (err u100))
(define-constant err-invalid-proposal (err u101))
(define-constant err-proposal-exists (err u102))
(define-constant err-proposal-not-found (err u103))
(define-constant err-insufficient-tokens (err u104))
(define-constant err-invalid-vote (err u105))
(define-constant err-already-voted (err u106))
(define-constant err-proposal-expired (err u107))
(define-constant err-proposal-not-active (err u108))
(define-constant err-invalid-delegation (err u109))
(define-constant err-quorum-not-met (err u110))
(define-constant err-invalid-threshold (err u111))
(define-constant err-execution-failed (err u112))
(define-constant err-invalid-stage (err u113))

;; Data Variables
(define-data-var proposal-counter uint u0)
(define-data-var governance-token principal tx-sender)
(define-data-var quorum-threshold uint u1000000) ;; 1M tokens minimum
(define-data-var proposal-duration uint u10080) ;; ~7 days in blocks
(define-data-var execution-delay uint u1440) ;; ~1 day delay
(define-data-var min-proposal-stake uint u10000) ;; Minimum tokens to propose
(define-data-var vote-decay-rate uint u95) ;; 95% power retention per period

;; Data Maps
(define-map proposals
    uint
    {
        proposer: principal,
        title: (string-utf8 100),
        description: (string-utf8 1000),
        action-codes: (list 10 uint),
        target-contracts: (list 10 principal),
        start-block: uint,
        end-block: uint,
        execution-block: uint,
        stage: (string-ascii 20),
        votes-for: uint,
        votes-against: uint,
        unique-voters: uint,
        quadratic-score: uint,
        executed: bool,
        cancelled: bool
    }
)

(define-map proposal-votes
    {proposal-id: uint, voter: principal}
    {
        vote-power: uint,
        vote-cost: uint,
        support: bool,
        delegated: bool,
        timestamp: uint
    }
)

(define-map vote-delegations
    principal
    {
        delegate: (optional principal),
        delegated-power: uint,
        expiry: uint,
        auto-renew: bool
    }
)

(define-map voter-history
    principal
    {
        proposals-voted: (list 200 uint),
        total-votes-cast: uint,
        delegation-received: uint,
        reputation-score: uint
    }
)

(define-map proposal-stages
    uint
    {
        discussion-end: uint,
        voting-end: uint,
        execution-start: uint,
        veto-end: uint
    }
)

(define-map token-locks
    principal
    {
        locked-amount: uint,
        unlock-block: uint,
        lock-reason: (string-ascii 20)
    }
)

;; Private Functions
(define-private (sqrt (n uint))
    (if (<= n u1)
        n
        (let ((x0 n)
              (x1 (/ (+ x0 u1) u2)))
            (if (< x1 x0)
                (let ((x2 (/ (+ x1 (/ n x1)) u2)))
                    (if (>= x2 x1)
                        x1
                        (let ((x3 (/ (+ x2 (/ n x2)) u2)))
                            (if (>= x3 x2) x2 x3)
                        )
                    )
                )
                x1
            )
        )
    )
)

(define-private (calculate-vote-cost (current-votes uint))
    (* (+ current-votes u1) (+ current-votes u1))
)

(define-private (calculate-quadratic-votes (tokens uint))
    (sqrt tokens)
)

(define-private (apply-vote-decay (vote-power uint) (blocks-elapsed uint))
    (let ((periods (/ blocks-elapsed u1440)))
        (if (is-eq periods u0)
            vote-power
            (if (is-eq periods u1)
                (/ (* vote-power (var-get vote-decay-rate)) u100)
            (if (is-eq periods u2)
                (/ (* vote-power (var-get vote-decay-rate) (var-get vote-decay-rate)) u10000)
            (if (is-eq periods u3)
                (/ (* vote-power (var-get vote-decay-rate) (var-get vote-decay-rate) (var-get vote-decay-rate)) u1000000)
                ;; For periods > 3, just return minimal value
                u1
            )))
        )
    )
)

(define-private (get-token-balance (account principal))
    ;; Placeholder - integrate with actual token contract
    u1000000
)

(define-private (lock-tokens (user principal) (amount uint) (duration uint) (reason (string-ascii 20)))
    (let ((current-lock (default-to {locked-amount: u0, unlock-block: u0, lock-reason: ""} 
                                   (map-get? token-locks user))))
        (map-set token-locks user {
            locked-amount: (+ (get locked-amount current-lock) amount),
            unlock-block: (+ stacks-block-height duration),
            lock-reason: reason
        })
        true
    )
)

(define-private (unlock-tokens (user principal) (amount uint))
    (match (map-get? token-locks user) 
        current-lock
        (if (>= stacks-block-height (get unlock-block current-lock))
            (begin
                (map-set token-locks user 
                    (merge current-lock {locked-amount: (- (get locked-amount current-lock) amount)}))
                true
            )
            false
        )
        false
    )
)

;; Public Functions
(define-public (create-proposal (title (string-utf8 100)) (description (string-utf8 1000))
                               (action-codes (list 10 uint)) (target-contracts (list 10 principal)))
    (let ((proposal-id (+ (var-get proposal-counter) u1))
          (user-balance (get-token-balance tx-sender))
          (start-block (+ stacks-block-height u144)) ;; 1 day discussion period
          (end-block (+ start-block (var-get proposal-duration))))
        
        (asserts! (>= user-balance (var-get min-proposal-stake)) err-insufficient-tokens)
        (asserts! (> (len action-codes) u0) err-invalid-proposal)
        (asserts! (is-eq (len action-codes) (len target-contracts)) err-invalid-proposal)
        
        (lock-tokens tx-sender (var-get min-proposal-stake) 
                    (+ (var-get proposal-duration) (var-get execution-delay)) "proposal")
        
        (map-set proposals proposal-id {
            proposer: tx-sender,
            title: title,
            description: description,
            action-codes: action-codes,
            target-contracts: target-contracts,
            start-block: start-block,
            end-block: end-block,
            execution-block: (+ end-block (var-get execution-delay)),
            stage: "discussion",
            votes-for: u0,
            votes-against: u0,
            unique-voters: u0,
            quadratic-score: u0,
            executed: false,
            cancelled: false
        })
        
        (map-set proposal-stages proposal-id {
            discussion-end: start-block,
            voting-end: end-block,
            execution-start: (+ end-block (var-get execution-delay)),
            veto-end: (+ end-block (* (var-get execution-delay) u2))
        })
        
        (var-set proposal-counter proposal-id)
        (ok proposal-id)
    )
)

(define-public (cast-vote (proposal-id uint) (token-amount uint) (support bool))
    (let ((proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
          (stages (unwrap! (map-get? proposal-stages proposal-id) err-proposal-not-found))
          (user-balance (get-token-balance tx-sender)))
        
        (asserts! (>= stacks-block-height (get start-block proposal)) err-proposal-not-active)
        (asserts! (< stacks-block-height (get end-block proposal)) err-proposal-expired)
        (asserts! (>= user-balance token-amount) err-insufficient-tokens)
        (asserts! (> token-amount u0) err-invalid-vote)
        
        (match (map-get? proposal-votes {proposal-id: proposal-id, voter: tx-sender})
            existing-vote err-already-voted
            (let ((vote-power (calculate-quadratic-votes token-amount))
                  (delegated-power (get-delegated-power tx-sender)))
                
                (lock-tokens tx-sender token-amount (var-get proposal-duration) "voting")
                
                (map-set proposal-votes {proposal-id: proposal-id, voter: tx-sender} {
                    vote-power: vote-power,
                    vote-cost: token-amount,
                    support: support,
                    delegated: false,
                    timestamp: stacks-block-height
                })
                
                (map-set proposals proposal-id 
                    (merge proposal {
                        votes-for: (if support 
                            (+ (get votes-for proposal) vote-power)
                            (get votes-for proposal)),
                        votes-against: (if (not support)
                            (+ (get votes-against proposal) vote-power)
                            (get votes-against proposal)),
                        unique-voters: (+ (get unique-voters proposal) u1),
                        quadratic-score: (+ (get quadratic-score proposal) vote-power),
                        stage: "voting"
                    }))
                
                (update-voter-history tx-sender proposal-id)
                (ok vote-power)
            )
        )
    )
)

(define-public (delegate-votes (delegate principal) (duration uint) (auto-renew bool))
    (let ((user-balance (get-token-balance tx-sender)))
        (asserts! (not (is-eq tx-sender delegate)) err-invalid-delegation)
        (asserts! (> user-balance u0) err-insufficient-tokens)
        (asserts! (> duration u0) err-invalid-vote)
        
        (map-set vote-delegations tx-sender {
            delegate: (some delegate),
            delegated-power: (calculate-quadratic-votes user-balance),
            expiry: (+ stacks-block-height duration),
            auto-renew: auto-renew
        })
        
        (ok true)
    )
)

(define-public (cast-delegated-vote (proposal-id uint) (delegator principal) (support bool))
    (let ((proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
          (delegation (unwrap! (map-get? vote-delegations delegator) err-invalid-delegation)))
        
        (asserts! (is-eq (some tx-sender) (get delegate delegation)) err-unauthorized)
        (asserts! (< stacks-block-height (get expiry delegation)) err-invalid-delegation)
        (asserts! (>= stacks-block-height (get start-block proposal)) err-proposal-not-active)
        (asserts! (< stacks-block-height (get end-block proposal)) err-proposal-expired)
        
        (match (map-get? proposal-votes {proposal-id: proposal-id, voter: delegator})
            existing-vote err-already-voted
            (let ((vote-power (get delegated-power delegation)))
                
                (map-set proposal-votes {proposal-id: proposal-id, voter: delegator} {
                    vote-power: vote-power,
                    vote-cost: u0,
                    support: support,
                    delegated: true,
                    timestamp: stacks-block-height
                })
                
                (map-set proposals proposal-id 
                    (merge proposal {
                        votes-for: (if support 
                            (+ (get votes-for proposal) vote-power)
                            (get votes-for proposal)),
                        votes-against: (if (not support)
                            (+ (get votes-against proposal) vote-power)
                            (get votes-against proposal)),
                        unique-voters: (+ (get unique-voters proposal) u1)
                    }))
                
                (ok vote-power)
            )
        )
    )
)

(define-public (execute-proposal (proposal-id uint))
    (let ((proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
          (stages (unwrap! (map-get? proposal-stages proposal-id) err-proposal-not-found)))
        
        (asserts! (>= stacks-block-height (get execution-start stages)) err-proposal-not-active)
        (asserts! (< stacks-block-height (get veto-end stages)) err-proposal-expired)
        (asserts! (not (get executed proposal)) err-invalid-proposal)
        (asserts! (not (get cancelled proposal)) err-invalid-proposal)
        (asserts! (> (get votes-for proposal) (get votes-against proposal)) err-invalid-vote)
        (asserts! (>= (+ (get votes-for proposal) (get votes-against proposal)) 
                     (var-get quorum-threshold)) err-quorum-not-met)
        
        (map-set proposals proposal-id 
            (merge proposal {
                executed: true,
                stage: "executed"
            }))
        
        ;; Execute proposal actions here
        ;; This would call the target contracts with action codes
        
        (unlock-tokens (get proposer proposal) (var-get min-proposal-stake))
        
        (ok true)
    )
)

(define-public (cancel-proposal (proposal-id uint))
    (let ((proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found)))
        (asserts! (is-eq tx-sender (get proposer proposal)) err-unauthorized)
        (asserts! (not (get executed proposal)) err-invalid-proposal)
        (asserts! (< stacks-block-height (get start-block proposal)) err-proposal-expired)
        
        (map-set proposals proposal-id 
            (merge proposal {
                cancelled: true,
                stage: "cancelled"
            }))
        
        (unlock-tokens tx-sender (var-get min-proposal-stake))
        
        (ok true)
    )
)

(define-public (emergency-veto (proposal-id uint))
    (let ((proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
          (stages (unwrap! (map-get? proposal-stages proposal-id) err-proposal-not-found)))
        
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        (asserts! (< stacks-block-height (get veto-end stages)) err-proposal-expired)
        (asserts! (not (get executed proposal)) err-invalid-proposal)
        
        (map-set proposals proposal-id 
            (merge proposal {
                cancelled: true,
                stage: "vetoed"
            }))
        
        (ok true)
    )
)

(define-public (update-governance-params (param (string-ascii 20)) (value uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-unauthorized)
        
        (if (is-eq param "quorum")
            (var-set quorum-threshold value)
        (if (is-eq param "duration")
            (var-set proposal-duration value)
        (if (is-eq param "delay")
            (var-set execution-delay value)
        (if (is-eq param "min-stake")
            (var-set min-proposal-stake value)
        (if (is-eq param "decay-rate")
            (begin
                (asserts! (<= value u100) err-invalid-threshold)
                (var-set vote-decay-rate value))
            false)))))
        
        (ok true)
    )
)

;; Private Helper Functions
(define-private (get-delegated-power (user principal))
    (match (map-get? vote-delegations user)
        delegation (if (< stacks-block-height (get expiry delegation))
                      (get delegated-power delegation)
                      u0)
        u0
    )
)

(define-private (update-voter-history (voter principal) (proposal-id uint))
    (let ((history (default-to {proposals-voted: (list), total-votes-cast: u0, 
                               delegation-received: u0, reputation-score: u0}
                              (map-get? voter-history voter)))
          (new-list (as-max-len? (append (get proposals-voted history) proposal-id) u200)))
        (match new-list
            updated-list
            (begin
                (map-set voter-history voter 
                    (merge history {
                        proposals-voted: updated-list,
                        total-votes-cast: (+ (get total-votes-cast history) u1),
                        reputation-score: (+ (get reputation-score history) u10)
                    }))
                true
            )
            false
        )
    )
)

;; Read-only Functions
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-proposal-stage (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (get stage proposal)
        "not-found"
    )
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-delegation (user principal))
    (map-get? vote-delegations user)
)

(define-read-only (get-voter-history (voter principal))
    (default-to {proposals-voted: (list), total-votes-cast: u0, 
                delegation-received: u0, reputation-score: u0}
        (map-get? voter-history voter))
)

(define-read-only (get-token-lock (user principal))
    (map-get? token-locks user)
)

(define-read-only (calculate-voting-power (tokens uint))
    (calculate-quadratic-votes tokens)
)

(define-read-only (get-governance-params)
    {
        quorum: (var-get quorum-threshold),
        duration: (var-get proposal-duration),
        delay: (var-get execution-delay),
        min-stake: (var-get min-proposal-stake),
        decay-rate: (var-get vote-decay-rate),
        total-proposals: (var-get proposal-counter)
    }
)