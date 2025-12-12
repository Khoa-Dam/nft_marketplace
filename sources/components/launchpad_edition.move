module vendor_nft::LaunchpadEdition {
    use std::signer;
    use std::string::String;
    use std::vector;
    use std::event;
    use std::timestamp;
    use cedra_framework::account;

    use vendor_nft::Config;
    use vendor_nft::LaunchpadTypes;
    use vendor_nft::NftCollection;
    use vendor_nft::Fees;

    /// Cau hinh 1 edition (1 artwork, nhieu ban giong nhau)
    struct EditionConfig has copy, drop, store {
        /// Id noi bo cua edition trong marketplace
        id: u64,
        /// Vi tao edition (nhan tien, quan ly phase...)
        creator: address,
        /// Id collection trong NftCollection (khong phai address)
        collection_id: u64,

        /// Ten edition
        title: String,
        /// Mo ta edition
        description: String,
        /// URI media chinh (co the dung cho metadata)
        media_uri: String,

        /// Tong supply toi da (0 = open edition)
        max_supply: u64,
        /// So NFT da mint
        minted: u64,
        /// So NFT da mint cho creator (reserve)
        minted_reserve: u64,
        /// So luong reserve cho creator (logic custom sau)
        reserved_for_creator: u64,

        /// Token dung de thanh toan khi mint (FA metadata addr)
        payment_metadata_addr: address,
        /// Danh sach phase (Whitelist / OG / Public...)
        phases: vector<LaunchpadTypes::Phase>,
        /// Danh sach dia chi duoc phep mint trong phase Whitelist Only
        whitelist: vector<address>,
        /// true = pause toan edition
        paused: bool,
    }

    /// Resource luu toan bo edition cua launchpad
    struct EditionStore has key {
        editions: vector<EditionConfig>,
    }

    /// Event khi tao edition moi (de FE/indexer bat id)
    struct EditionCreatedEvent has copy, drop, store {
        id: u64,
        creator: address,
    }

    /// Resource chua EventHandle cho Edition
    struct EditionEvents has key {
        edition_created: event::EventHandle<EditionCreatedEvent>,
    }

    /// View struct tra ve cho FE
    struct EditionView has copy, drop, store {
        id: u64,
        creator: address,
        collection_id: u64,
        title: String,
        description: String,
        media_uri: String,
        max_supply: u64,
        minted: u64,
        minted_reserve: u64,
        reserved_for_creator: u64,
        payment_metadata_addr: address,
        phases: vector<LaunchpadTypes::PhaseView>,
        whitelist: vector<address>,
        paused: bool,
    }

    public fun get_view_title(view: &EditionView): String { view.title }
    public fun get_view_price(view: &EditionView, phase_idx: u64): u64 {
        let p_view = vector::borrow(&view.phases, phase_idx);
        LaunchpadTypes::get_view_price(p_view)
    }
    public fun get_view_minted(view: &EditionView): u64 { view.minted }
    public fun get_view_reserved(view: &EditionView): u64 { view.reserved_for_creator }
    public fun get_view_reserve_minted(view: &EditionView): u64 { view.minted_reserve }

    const E_STORE_ALREADY_EXISTS: u64 = 100;
    const E_STORE_NOT_INITIALIZED: u64 = 101;
    const E_EVENTS_ALREADY_EXISTS: u64 = 102;
    const E_EDITION_NOT_FOUND: u64 = 103;
    const E_EDITION_PAUSED: u64 = 104;
    const E_INVALID_AMOUNT: u64 = 105;
    const E_SUPPLY_REACHED: u64 = 106;
    const E_PHASE_NOT_LIVE: u64 = 107;
    const E_NOT_CREATOR: u64 = 108;
    const E_NOT_WHITELISTED: u64 = 109;

    fun addr(): address {
        @vendor_nft
    }

    /// Khoi tao store luu Edition, chi @vendor_nft goi 1 lan
    public entry fun init_store(admin: &signer) {
        let a = signer::address_of(admin);
        assert!(a == addr(), E_STORE_NOT_INITIALIZED);
        assert!(!exists<EditionStore>(a), E_STORE_ALREADY_EXISTS);

        move_to(
            admin,
            EditionStore {
                editions: vector::empty<EditionConfig>(),
            },
        );
    }

    /// Khoi tao event handle cho Edition
    public entry fun init_events(admin: &signer) {
        let a = signer::address_of(admin);
        assert!(a == addr(), E_STORE_NOT_INITIALIZED);
        assert!(!exists<EditionEvents>(a), E_EVENTS_ALREADY_EXISTS);

        move_to(
            admin,
            EditionEvents {
                edition_created: account::new_event_handle<EditionCreatedEvent>(admin),
            },
        );
    }

    /// Tim 1 edition (mutable) theo id trong store
    fun find_edition_mut(
        store: &mut EditionStore,
        edition_id: u64,
    ): &mut EditionConfig {
        let i = 0;
        let len = vector::length(&store.editions);
        while (i < len) {
            let e_ref = vector::borrow_mut(&mut store.editions, i);
            if (e_ref.id == edition_id) {
                return e_ref
            };
            i = i + 1;
        };
        abort E_EDITION_NOT_FOUND
    }

    /// Tim 1 edition (immutable) theo id trong store
    fun find_edition(
        store: &EditionStore,
        edition_id: u64,
    ): &EditionConfig {
        let i = 0;
        let len = vector::length(&store.editions);
        while (i < len) {
            let e_ref = vector::borrow(&store.editions, i);
            if (e_ref.id == edition_id) {
                return e_ref
            };
            i = i + 1;
        };
        abort E_EDITION_NOT_FOUND
    }

    /// Tao 1 edition launch moi gan voi 1 collection co san
    public entry fun create_edition_launch(
        creator: &signer,

        // Id collection da tao san trong NftCollection
        collection_id: u64,

        // Thong tin edition
        title: String,
        description: String,
        media_uri: String,
        max_supply: u64,
        reserved_for_creator: u64,
        // Token thanh toan (FA metadata address)
        payment_metadata_addr: address,

        // Phase dau tien (vd "Whitelist" hoac "Public")
        phase_label: String,
        phase_price: u64,
        phase_start_time: u64,
        phase_end_time: u64,
        phase_max_total_mint: u64,
        phase_max_per_wallet: u64,
        phase_whitelist_only: bool,
        phase_kind: u8,
    ) acquires EditionStore, EditionEvents {
        let store = borrow_global_mut<EditionStore>(addr());
        let creator_addr = signer::address_of(creator);

        // ID moi cho edition
        let edition_id = Config::next_edition_id();

        // Phase dau tien
        let first_phase = LaunchpadTypes::new_phase(
            0,                      // phase_id trong edition
            phase_label,
            phase_start_time,
            phase_end_time,
            phase_price,
            phase_max_total_mint,
            phase_max_per_wallet,
            phase_whitelist_only,
            phase_kind,
        );

        let phases = vector::empty<LaunchpadTypes::Phase>();
        vector::push_back(&mut phases, first_phase);

        let edition = EditionConfig {
            id: edition_id,
            creator: creator_addr,
            collection_id,
            title,
            description,
            media_uri,
            max_supply,
            minted: 0,
            minted_reserve: 0,
            reserved_for_creator,
            payment_metadata_addr,
            phases,
            whitelist: vector::empty<address>(),
            paused: false,
        };

        vector::push_back(&mut store.editions, edition);

        // Emit event de FE lay edition_id tu tx result
        let events = borrow_global_mut<EditionEvents>(addr());
        event::emit_event(
            &mut events.edition_created,
            EditionCreatedEvent {
                id: edition_id,
                creator: creator_addr,
            },
        );
    }

    /// Creator co the pause/unpause 1 edition
    public entry fun pause_edition(
        creator: &signer,
        edition_id: u64,
        pause: bool,
    ) acquires EditionStore {
        let store = borrow_global_mut<EditionStore>(addr());
        let edition = find_edition_mut(store, edition_id);
        let creator_addr = signer::address_of(creator);
        assert!(edition.creator == creator_addr, E_NOT_CREATOR);
        edition.paused = pause;
    }

    /// Creator them phase moi cho 1 edition
    public entry fun add_phase(
        creator: &signer,
        edition_id: u64,
        phase_label: String,
        phase_price: u64,
        phase_start_time: u64,
        phase_end_time: u64,
        phase_max_total_mint: u64,
        phase_max_per_wallet: u64,
        phase_whitelist_only: bool,
        phase_kind: u8,
    ) acquires EditionStore {
        let store = borrow_global_mut<EditionStore>(addr());
        let edition = find_edition_mut(store, edition_id);
        let creator_addr = signer::address_of(creator);
        assert!(edition.creator == creator_addr, E_NOT_CREATOR);

        let next_phase_id = vector::length(&edition.phases);

        let phase = LaunchpadTypes::new_phase(
            next_phase_id,
            phase_label,
            phase_start_time,
            phase_end_time,
            phase_price,
            phase_max_total_mint,
            phase_max_per_wallet,
            phase_whitelist_only,
            phase_kind,
        );

        vector::push_back(&mut edition.phases, phase);
    }

    /// Creator them user vao whitelist
    public entry fun add_to_whitelist(
        creator: &signer,
        edition_id: u64,
        users: vector<address>,
    ) acquires EditionStore {
        let store = borrow_global_mut<EditionStore>(addr());
        let edition = find_edition_mut(store, edition_id);
        let creator_addr = signer::address_of(creator);
        assert!(edition.creator == creator_addr, E_NOT_CREATOR);
        
        vector::append(&mut edition.whitelist, users);
    }

    /// Mint NFT tu 1 edition trong 1 phase
    public entry fun mint_edition(
        buyer: &signer,
        edition_id: u64,
        phase_id: u64,
        amount: u64,
    ) acquires EditionStore {
        assert!(amount > 0, E_INVALID_AMOUNT);

        let store = borrow_global_mut<EditionStore>(addr());
        let edition = find_edition_mut(store, edition_id);

        assert!(!edition.paused, E_EDITION_PAUSED);

        // Check supply tong edition (tru reserve)
        if (edition.max_supply > 0) {
            // So luong public duoc phep mint = Max - Reserved
            let public_supply = edition.max_supply - edition.reserved_for_creator;
            // So luong da mint public = Total Minted - Minted Reserve
            let public_minted = edition.minted - edition.minted_reserve;
            
            assert!(
                public_minted + amount <= public_supply,
                E_SUPPLY_REACHED
            );
        };

        // Lay phase & check phase live
        let phase_ref = LaunchpadTypes::find_phase_mut(&mut edition.phases, phase_id);
        let now = timestamp::now_seconds();
        let status = LaunchpadTypes::phase_status(phase_ref, now);
        assert!(
            status == LaunchpadTypes::phase_status_live(),
            E_PHASE_NOT_LIVE
        );

        // Check supply theo phase
        if (LaunchpadTypes::get_max_total_mint(phase_ref) > 0) {
            assert!(
                LaunchpadTypes::get_minted(phase_ref) + amount <= LaunchpadTypes::get_max_total_mint(phase_ref),
                E_SUPPLY_REACHED
            );
        };

        // Check Whitelist
        if (LaunchpadTypes::is_whitelist_only(phase_ref)) {
            assert!(
                vector::contains(&edition.whitelist, &signer::address_of(buyer)), 
                E_NOT_WHITELISTED
            );
        };

        let buyer_addr = signer::address_of(buyer);
        let total_price = LaunchpadTypes::get_price(phase_ref) * amount;

        // Thanh toan: platform fee + phan con lai cho creator
        let (_, _) = Fees::distribute_simple(
            buyer,
            edition.payment_metadata_addr,
            total_price,
            edition.creator,
        );

        // Mint NFT cho buyer - 1 NFT / vong
        let i = 0;
        while (i < amount) {
            NftCollection::mint_edition_nft(
                edition.collection_id,
                buyer_addr,
                &edition.media_uri,
            );
            i = i + 1;
        };

        // Cap nhat thong ke
        edition.minted = edition.minted + amount;
        LaunchpadTypes::increase_phase_minted(phase_ref, amount);
    }

    /// Creator mint tu nguon du tru (Reserve)
    ///
    /// - Chi creator duoc goi
    /// - Khong mat phi (hoac co the them phi neu muon)
    /// - Khong can phase, creator co the mint bat cu luc nao (hoac chi khi paused = false?)
    public entry fun mint_from_reserve(
        creator: &signer,
        edition_id: u64,
        amount: u64,
    ) acquires EditionStore {
        assert!(amount > 0, E_INVALID_AMOUNT);

        let store = borrow_global_mut<EditionStore>(addr());
        let edition = find_edition_mut(store, edition_id);
    
        let creator_addr = signer::address_of(creator);
        assert!(edition.creator == creator_addr, E_NOT_CREATOR);
        
        // Check reserve quota
        // minted_reserve + amount <= reserved_for_creator
        assert!(
            edition.minted_reserve + amount <= edition.reserved_for_creator,
            E_SUPPLY_REACHED
        );

        // Check total supply (just in case)
        if (edition.max_supply > 0) {
             assert!(
                edition.minted + amount <= edition.max_supply,
                E_SUPPLY_REACHED
            );
        };

        // Mint NFT cho creator (loop)
        let i = 0;
        while (i < amount) {
            NftCollection::mint_edition_nft(
                edition.collection_id,
                creator_addr, // Mint ve cho chinh creator
                &edition.media_uri,
            );
            i = i + 1;
        };

        // Update stats
        edition.minted = edition.minted + amount;
        edition.minted_reserve = edition.minted_reserve + amount;
    }

    /// Helper view function
    fun to_view(edition: &EditionConfig, now: u64): EditionView {
        let phase_views = vector::empty<LaunchpadTypes::PhaseView>();
        let i = 0;
        let len = vector::length(&edition.phases);
        while (i < len) {
            let p = vector::borrow(&edition.phases, i);
            let v = LaunchpadTypes::phase_to_view(p, now);
            vector::push_back(&mut phase_views, v);
            i = i + 1;
        };

        EditionView {
            id: edition.id,
            creator: edition.creator,
            collection_id: edition.collection_id,
            title: edition.title,
            description: edition.description,
            media_uri: edition.media_uri,
            max_supply: edition.max_supply,
            minted: edition.minted,
            minted_reserve: edition.minted_reserve,
            reserved_for_creator: edition.reserved_for_creator,
            payment_metadata_addr: edition.payment_metadata_addr,
            phases: phase_views,
            whitelist: edition.whitelist,
            paused: edition.paused,
        }
    }

    // View: 1 edition cu the
    #[view]
    public fun get_edition(edition_id: u64): EditionView acquires EditionStore {
        let store = borrow_global<EditionStore>(addr());
        let edition_ref = find_edition(store, edition_id);
        let now = timestamp::now_seconds();
        to_view(edition_ref, now)
    }

    // View: tat ca edition cua 1 creator (dung cho dashboard cua creator)
    #[view]
    public fun get_editions_by_creator(creator: address): vector<EditionView> acquires EditionStore {
        let store = borrow_global<EditionStore>(addr());
        let now = timestamp::now_seconds();

        let result = vector::empty<EditionView>();
        let i = 0;
        let len = vector::length(&store.editions);
        while (i < len) {
            let e = vector::borrow(&store.editions, i);
            if (e.creator == creator) {
                let view = to_view(e, now);
                vector::push_back(&mut result, view);
            };
            i = i + 1;
        };
        result
    }
}
