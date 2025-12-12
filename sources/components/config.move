module vendor_nft::Config {
    use std::signer;
    use std::vector;
    use cedra_framework::account;
    use std::event;

    // friend vendor_nft::LaunchpadEdition;
    // friend vendor_nft::LaunchpadDrop;
    friend vendor_nft::Listings;
    friend vendor_nft::Bids;
    friend vendor_nft::LaunchpadEdition;
    
    /// Cau hinh global cho toan san
    struct GlobalConfig has key {
        /// Admin co quyen doi fee, token payment...
        admin: address,
        /// Vi nhan platform fee
        fee_receiver: address,
        /// Fee tinh theo basis points (bps), 10_000 = 100%
        fee_bps: u64,
        /// Danh sach token thanh toan duoc phep (FA metadata address)
        allowed_payment_assets: vector<address>,
        /// Counter id cho listing
        next_listing_id: u64,
        /// Counter id cho bid
        next_bid_id: u64,
        /// Counter id cho edition launchpad
        next_edition_id: u64,
        /// Counter id cho drop launchpad
        next_drop_id: u64,
        /// Trang thai tam dung khan cap
        paused: bool,
        /// Events
        update_admin_events: event::EventHandle<UpdateAdminEvent>,
        set_fee_events: event::EventHandle<SetFeeEvent>,
        set_fee_receiver_events: event::EventHandle<SetFeeReceiverEvent>,
        add_payment_asset_events: event::EventHandle<AddPaymentAssetEvent>,
        remove_payment_asset_events: event::EventHandle<RemovePaymentAssetEvent>,
    }

    struct UpdateAdminEvent has drop, store { old_admin: address, new_admin: address }
    struct SetFeeEvent has drop, store { old_fee: u64, new_fee: u64 }
    struct SetFeeReceiverEvent has drop, store { old_receiver: address, new_receiver: address }
    struct AddPaymentAssetEvent has drop, store { asset: address }
    struct RemovePaymentAssetEvent has drop, store { asset: address }

    const E_ALREADY_INIT: u64 = 10;
    const E_ADDR_NOT_MARKET: u64 = 11;
    const E_INVALID_FEE: u64 = 12;
    const E_NOT_ADMIN: u64 = 13;
    const E_DUPLICATE_ASSET: u64 = 14;

    fun config_address(): address {
        @vendor_nft
    }

    fun assert_admin(admin: &signer) acquires GlobalConfig {
        let cfg = borrow_global<GlobalConfig>(config_address());
        let sender = signer::address_of(admin);
        assert!(sender == cfg.admin, E_NOT_ADMIN);
    }

    public entry fun update_admin(admin: &signer, new_admin: address) acquires GlobalConfig {
        assert_admin(admin);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let old_admin = cfg.admin;
        cfg.admin = new_admin;
        event::emit_event(&mut cfg.update_admin_events, UpdateAdminEvent { old_admin, new_admin });
    }

    /// Khoi tao GlobalConfig mot lan tai @vendor_nft
    public entry fun init(admin: &signer) {
        let addr = signer::address_of(admin);
        assert!(addr == config_address(), E_ADDR_NOT_MARKET);
        let exists_cfg = exists<GlobalConfig>(addr);
        assert!(!exists_cfg, E_ALREADY_INIT);

        move_to(
            admin,
            GlobalConfig {
                admin: addr,
                fee_receiver: addr,
                fee_bps: 250, // 2.5% mac dinh
                allowed_payment_assets: vector::empty<address>(),
                next_listing_id: 0,
                next_bid_id: 0,
                next_edition_id: 0,
                next_drop_id: 0,
                paused: false,
                update_admin_events: account::new_event_handle<UpdateAdminEvent>(admin),
                set_fee_events: account::new_event_handle<SetFeeEvent>(admin),
                set_fee_receiver_events: account::new_event_handle<SetFeeReceiverEvent>(admin),
                add_payment_asset_events: account::new_event_handle<AddPaymentAssetEvent>(admin),
                remove_payment_asset_events: account::new_event_handle<RemovePaymentAssetEvent>(admin),
            },
        );
    }

    public entry fun set_fee(admin: &signer, new_fee_bps: u64) acquires GlobalConfig {
        assert_admin(admin);
        assert!(new_fee_bps <= 10_000, E_INVALID_FEE);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let old_fee = cfg.fee_bps;
        cfg.fee_bps = new_fee_bps;
        event::emit_event(&mut cfg.set_fee_events, SetFeeEvent { old_fee, new_fee: new_fee_bps });
    }

    public entry fun set_fee_receiver(admin: &signer, receiver: address) acquires GlobalConfig {
        assert_admin(admin);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let old_receiver = cfg.fee_receiver;
        cfg.fee_receiver = receiver;
        event::emit_event(&mut cfg.set_fee_receiver_events, SetFeeReceiverEvent { old_receiver, new_receiver: receiver });
    }

    public entry fun add_payment_asset(admin: &signer, metadata_addr: address) acquires GlobalConfig {
        assert_admin(admin);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let (found, _) = vector::index_of(&cfg.allowed_payment_assets, &metadata_addr);
        assert!(!found, E_DUPLICATE_ASSET);
        vector::push_back(&mut cfg.allowed_payment_assets, metadata_addr);
        event::emit_event(&mut cfg.add_payment_asset_events, AddPaymentAssetEvent { asset: metadata_addr });
    }

    public entry fun remove_payment_asset(admin: &signer, metadata_addr: address) acquires GlobalConfig {
        assert_admin(admin);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let (found, index) = vector::index_of(&cfg.allowed_payment_assets, &metadata_addr);
        if (found) {
            vector::remove(&mut cfg.allowed_payment_assets, index);
            event::emit_event(&mut cfg.remove_payment_asset_events, RemovePaymentAssetEvent { asset: metadata_addr });
        };
    }

    public entry fun set_pause(admin: &signer, paused: bool) acquires GlobalConfig {
        assert_admin(admin);
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        cfg.paused = paused;
    }

    public fun is_paused(): bool acquires GlobalConfig {
        let cfg = borrow_global<GlobalConfig>(config_address());
        cfg.paused
    }

    public fun is_allowed_payment_asset(addr: address): bool acquires GlobalConfig {
        let cfg = borrow_global<GlobalConfig>(config_address());
        let i = 0;
        let len = vector::length(&cfg.allowed_payment_assets);
        while (i < len) {
            let a_ref = vector::borrow(&cfg.allowed_payment_assets, i);
            if (*a_ref == addr) {
                return true
            };
            i = i + 1;
        };
        false
    }

    public(friend) fun next_listing_id(): u64 acquires GlobalConfig {
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let id = cfg.next_listing_id;
        cfg.next_listing_id = id + 1;
        id
    }

    public(friend) fun next_bid_id(): u64 acquires GlobalConfig {
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let id = cfg.next_bid_id;
        cfg.next_bid_id = id + 1;
        id
    }

    public(friend) fun next_edition_id(): u64 acquires GlobalConfig {
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let id = cfg.next_edition_id;
        cfg.next_edition_id = id + 1;
        id
    }

    public(friend) fun next_drop_id(): u64 acquires GlobalConfig {
        let cfg = borrow_global_mut<GlobalConfig>(config_address());
        let id = cfg.next_drop_id;
        cfg.next_drop_id = id + 1;
        id
    }

    // View: tra ve (fee_bps, fee_receiver)
    #[view]
    public fun get_fee_info(): (u64, address) acquires GlobalConfig {
        let cfg = borrow_global<GlobalConfig>(config_address());
        (cfg.fee_bps, cfg.fee_receiver)
    }
}
