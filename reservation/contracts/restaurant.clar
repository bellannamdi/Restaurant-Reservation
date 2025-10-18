;; Restaurant Reservation Token System
;; A decentralized reservation management system with token-based bookings

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-time (err u104))
(define-constant err-already-confirmed (err u105))
(define-constant err-insufficient-deposit (err u106))
(define-constant err-past-cancellation (err u107))
(define-constant err-invalid-capacity (err u108))

;; Data Variables
(define-data-var reservation-nonce uint u0)
(define-data-var min-deposit uint u1000000) ;; 1 STX in microSTX
(define-data-var cancellation-window uint u86400) ;; 24 hours in seconds

;; Data Maps
(define-map restaurants 
    principal 
    {
        name: (string-ascii 50),
        capacity: uint,
        active: bool,
        total-reservations: uint
    }
)

(define-map reservations 
    uint 
    {
        restaurant: principal,
        guest: principal,
        time-slot: uint,
        party-size: uint,
        deposit: uint,
        status: (string-ascii 20),
        created-at: uint,
        confirmed: bool
    }
)

(define-map time-slots 
    {restaurant: principal, time-slot: uint}
    {
        available-capacity: uint,
        reservations: (list 20 uint)
    }
)

(define-map guest-reservations
    principal
    (list 50 uint)
)

(define-map restaurant-earnings
    principal
    uint
)

;; Read-only functions
(define-read-only (get-restaurant (restaurant principal))
    (map-get? restaurants restaurant)
)

(define-read-only (get-reservation (reservation-id uint))
    (map-get? reservations reservation-id)
)

(define-read-only (get-time-slot-availability (restaurant principal) (time-slot uint))
    (map-get? time-slots {restaurant: restaurant, time-slot: time-slot})
)

(define-read-only (get-guest-reservations (guest principal))
    (default-to (list) (map-get? guest-reservations guest))
)

(define-read-only (get-restaurant-earnings (restaurant principal))
    (default-to u0 (map-get? restaurant-earnings restaurant))
)

(define-read-only (get-min-deposit)
    (var-get min-deposit)
)

(define-read-only (get-cancellation-window)
    (var-get cancellation-window)
)

;; Private functions
(define-private (add-reservation-to-guest (guest principal) (reservation-id uint))
    (let ((current-list (default-to (list) (map-get? guest-reservations guest))))
        (map-set guest-reservations guest (unwrap-panic (as-max-len? (append current-list reservation-id) u50)))
    )
)

(define-private (add-reservation-to-slot (restaurant principal) (time-slot uint) (reservation-id uint))
    (let (
        (slot-data (default-to 
            {available-capacity: u0, reservations: (list)}
            (map-get? time-slots {restaurant: restaurant, time-slot: time-slot})
        ))
        (current-reservations (get reservations slot-data))
    )
        (map-set time-slots 
            {restaurant: restaurant, time-slot: time-slot}
            {
                available-capacity: (get available-capacity slot-data),
                reservations: (unwrap-panic (as-max-len? (append current-reservations reservation-id) u20))
            }
        )
    )
)

;; Public functions - Restaurant Management
(define-public (register-restaurant (name (string-ascii 50)) (capacity uint))
    (begin
        (asserts! (> capacity u0) err-invalid-capacity)
        (asserts! (is-none (map-get? restaurants tx-sender)) err-already-exists)
        (ok (map-set restaurants tx-sender {
            name: name,
            capacity: capacity,
            active: true,
            total-reservations: u0
        }))
    )
)

(define-public (update-restaurant-capacity (new-capacity uint))
    (let ((restaurant-data (unwrap! (map-get? restaurants tx-sender) err-not-found)))
        (asserts! (> new-capacity u0) err-invalid-capacity)
        (ok (map-set restaurants tx-sender (merge restaurant-data {capacity: new-capacity})))
    )
)

(define-public (toggle-restaurant-status)
    (let ((restaurant-data (unwrap! (map-get? restaurants tx-sender) err-not-found)))
        (ok (map-set restaurants tx-sender (merge restaurant-data {active: (not (get active restaurant-data))})))
    )
)

(define-public (initialize-time-slot (time-slot uint) (capacity uint))
    (let ((restaurant-data (unwrap! (map-get? restaurants tx-sender) err-not-found)))
        (asserts! (> time-slot block-height) err-invalid-time)
        (asserts! (<= capacity (get capacity restaurant-data)) err-invalid-capacity)
        (ok (map-set time-slots 
            {restaurant: tx-sender, time-slot: time-slot}
            {available-capacity: capacity, reservations: (list)}
        ))
    )
)

;; Public functions - Reservation Management
(define-public (create-reservation (restaurant principal) (time-slot uint) (party-size uint))
    (let (
        (restaurant-data (unwrap! (map-get? restaurants restaurant) err-not-found))
        (slot-data (unwrap! (map-get? time-slots {restaurant: restaurant, time-slot: time-slot}) err-not-found))
        (reservation-id (+ (var-get reservation-nonce) u1))
        (deposit-amount (var-get min-deposit))
    )
        (asserts! (get active restaurant-data) err-unauthorized)
        (asserts! (> time-slot block-height) err-invalid-time)
        (asserts! (>= (get available-capacity slot-data) party-size) err-invalid-capacity)
        
        ;; Transfer deposit
        (try! (stx-transfer? deposit-amount tx-sender (as-contract tx-sender)))
        
        ;; Create reservation
        (map-set reservations reservation-id {
            restaurant: restaurant,
            guest: tx-sender,
            time-slot: time-slot,
            party-size: party-size,
            deposit: deposit-amount,
            status: "pending",
            created-at: block-height,
            confirmed: false
        })
        
        ;; Update slot capacity
        (map-set time-slots 
            {restaurant: restaurant, time-slot: time-slot}
            (merge slot-data {available-capacity: (- (get available-capacity slot-data) party-size)})
        )
        
        ;; Update restaurant stats
        (map-set restaurants restaurant 
            (merge restaurant-data {total-reservations: (+ (get total-reservations restaurant-data) u1)})
        )
        
        ;; Add to guest list
        (add-reservation-to-guest tx-sender reservation-id)
        (add-reservation-to-slot restaurant time-slot reservation-id)
        
        (var-set reservation-nonce reservation-id)
        (ok reservation-id)
    )
)

(define-public (confirm-reservation (reservation-id uint))
    (let ((reservation-data (unwrap! (map-get? reservations reservation-id) err-not-found)))
        (asserts! (is-eq tx-sender (get restaurant reservation-data)) err-unauthorized)
        (asserts! (not (get confirmed reservation-data)) err-already-confirmed)
        
        (ok (map-set reservations reservation-id (merge reservation-data {
            confirmed: true,
            status: "confirmed"
        })))
    )
)

(define-public (cancel-reservation (reservation-id uint))
    (let (
        (reservation-data (unwrap! (map-get? reservations reservation-id) err-not-found))
        (time-until-reservation (- (get time-slot reservation-data) block-height))
        (refund-amount (get deposit reservation-data))
    )
        (asserts! (is-eq tx-sender (get guest reservation-data)) err-unauthorized)
        (asserts! (>= time-until-reservation (var-get cancellation-window)) err-past-cancellation)
        
        ;; Refund deposit
        (try! (as-contract (stx-transfer? refund-amount tx-sender (get guest reservation-data))))
        
        ;; Update reservation status
        (map-set reservations reservation-id (merge reservation-data {status: "cancelled"}))
        
        ;; Restore slot capacity
        (let (
            (slot-key {restaurant: (get restaurant reservation-data), time-slot: (get time-slot reservation-data)})
            (slot-data (unwrap! (map-get? time-slots slot-key) err-not-found))
        )
            (map-set time-slots slot-key
                (merge slot-data {
                    available-capacity: (+ (get available-capacity slot-data) (get party-size reservation-data))
                })
            )
        )
        
        (ok true)
    )
)

(define-public (complete-reservation (reservation-id uint))
    (let ((reservation-data (unwrap! (map-get? reservations reservation-id) err-not-found)))
        (asserts! (is-eq tx-sender (get restaurant reservation-data)) err-unauthorized)
        (asserts! (get confirmed reservation-data) err-unauthorized)
        
        ;; Transfer deposit to restaurant
        (try! (as-contract (stx-transfer? 
            (get deposit reservation-data) 
            tx-sender 
            (get restaurant reservation-data)
        )))
        
        ;; Update earnings
        (map-set restaurant-earnings 
            (get restaurant reservation-data)
            (+ (get-restaurant-earnings (get restaurant reservation-data)) (get deposit reservation-data))
        )
        
        ;; Update status
        (ok (map-set reservations reservation-id (merge reservation-data {status: "completed"})))
    )
)

;; Admin functions
(define-public (set-min-deposit (new-deposit uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (var-set min-deposit new-deposit))
    )
)

(define-public (set-cancellation-window (new-window uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (var-set cancellation-window new-window))
    )
)