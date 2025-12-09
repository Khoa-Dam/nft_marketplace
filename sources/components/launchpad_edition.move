module vendor_nft::LaunchpadEdition {
    use std::signer;
    use std::string::{Self, String};
    use std::vector;
    use std::event;
    use std::timestamp;

    use vendor_nft::Config;
    use vendor_nft::LaunchpadTypes;
    use vendor_nft::NftCollection;
    use vendor_nft::Fees;

    /// Cấu hình 1 edition (1 artwork, nhiều bản giống nhau)
    struct EditionConfig has copy, drop, store {
        /// Id nội bộ của edition trong marketplace
        id: u64,
        /// Ví tạo edition (nhận tiền, quản lý phase...)
        creator: address,
        /// Địa chỉ collection NFT chứa edition này
        collection_addr: address,

        /// Tên edition
        title: String,
        /// Mô tả edition
        description: String,
        /// URI media chính (có thể dùng cho metadata)
        media_uri: String,

        /// Tổng supply tối đa (0 = open edition)
        max_supply: u64,
        /// Số NFT đã mint
        minted: u64,
        /// Số lượng reserve cho creator (logic hiển thị / mint riêng)
        reserved_for_creator: u64,

        /// Token dùng để thanh toán khi mint (FA metadata addr)
        payment_metadata_addr: address,
        /// Danh sách phase (Whitelist / OG / Public...)
        phases: vector<LaunchpadTypes::Phase>,
        /// true = pause toàn edition
        paused: bool,
    }

    /// Resource lưu toàn bộ edition của launchpad
    struct EditionStore has key {
        editions: vector<EditionConfig>,
    }

    /// Event khi tạo edition mới (để FE bắt id)
    struct EditionCreatedEvent has copy, drop, store {
        id: u64,
        creator: address,
    }

    /// Resource chứa EventHandle cho Edition
    struct EditionEvents has key {
        edition_created: event::EventHandle<EditionCreatedEvent>,
    }

    /// View struct trả về cho FE
    struct EditionView has copy, drop, store {
        id: u64,
        creator: address,
        collection_addr: address,
        title: String,
        description: String,
        media_uri: String,
        max_supply: u64,
        minted: u64,
        reserved_for_creator: u64,
        payment_metadata_addr: address,
        phases: vector<LaunchpadTypes::PhaseView>,
        paused: bool,
    }

    const E_STORE_ALREADY_EXISTS: u64 = 100;
    const E_STORE_NOT_INITIALIZED: u64 = 101;
    const E_EVENTS_ALREADY_EXISTS: u64 = 102;
    const E_EDITION_NOT_FOUND: u64 = 103;
    const E_EDITION_PAUSED: u64 = 104;
    const E_INVALID_AMOUNT: u64 = 105;
    const E_SUPPLY_REACHED: u64 = 106;
    const E_PHASE_NOT_LIVE: u64 = 107;
    const E_NOT_CREATOR: u64 = 108;

    fun addr(): address {
        @vendor_nft
    }

    /// Khởi tạo store lưu Edition, chỉ @vendor_nft gọi 1 lần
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

    /// Khởi tạo event handle cho Edition
    public entry fun init_events(admin: &signer) {
        let a = signer::address_of(admin);
        assert!(a == addr(), E_STORE_NOT_INITIALIZED);
        assert!(!exists<EditionEvents>(a), E_EVENTS_ALREADY_EXISTS);

        move_to(
            admin,
            EditionEvents {
                edition_created: event::new_event_handle<EditionCreatedEvent>(admin),
            },
        );
    }

    fun borrow_store_mut(): &mut EditionStore acquires EditionStore {
        borrow_global_mut<EditionStore>(addr())
    }

    fun borrow_store(): &EditionStore acquires EditionStore {
        borrow_global<EditionStore>(addr())
    }

    /// Tìm 1 edition (mutable) theo id trong store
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

    /// Tìm 1 edition (immutable)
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

    /// Tạo 1 edition launch mới + phase đầu tiên
    public entry fun create_edition_launch(
        creator: &signer,

        /// Thông tin edition
        title: String,
        description: String,
        media_uri: String,
        max_supply: u64,
        reserved_for_creator: u64,
        /// Token thanh toán (FA metadata address)
        payment_metadata_addr: address,

        /// Phase đầu tiên (vd "Whitelist" hoặc "Public")
        phase_label: String,
        phase_price: u64,
        phase_start_time: u64,
        phase_end_time: u64,
        phase_max_total_mint: u64,
        phase_max_per_wallet: u64,
        phase_whitelist_only: bool,
        phase_kind: u8,
    ) acquires EditionStore, EditionEvents {
        let store = borrow_store_mut();
        let creator_addr = signer::address_of(creator);

        // TODO: bạn có thể check payment_metadata_addr có nằm trong Config::allowed_payment_assets hay không
        // bằng cách gọi Config::is_allowed_payment_asset(payment_metadata_addr)

        // Tạo NFT collection cho edition này
        let collection_addr = NftCollection::create_collection(
            creator,
            &title,
            &description,
            &media_uri,
        );

        // ID mới cho edition
        let edition_id = Config::next_edition_id();

        // Phase đầu tiên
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
            collection_addr,
            title,
            description,
            media_uri,
            max_supply,
            minted: 0,
            reserved_for_creator,
            payment_metadata_addr,
            phases,
            paused: false,
        };

        vector::push_back(&mut store.editions, edition);

        // Emit event để FE lấy edition_id từ tx result
        let events = borrow_global_mut<EditionEvents>(addr());
        event::emit(
            &mut events.edition_created,
            EditionCreatedEvent {
                id: edition_id,
                creator: creator_addr,
            },
        );
    }

    /// Creator có thể pause/unpause edition
    public entry fun pause_edition(
        creator: &signer,
        edition_id: u64,
        pause: bool,
    ) acquires EditionStore {
        let store = borrow_store_mut();
        let edition = find_edition_mut(store, edition_id);
        let creator_addr = signer::address_of(creator);
        assert!(edition.creator == creator_addr, E_NOT_CREATOR);
        edition.paused = pause;
    }

    /// Creator thêm phase mới cho edition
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
        let store = borrow_store_mut();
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

    /// Mint NFT từ 1 edition trong 1 phase
    public entry fun mint_edition(
        buyer: &signer,
        edition_id: u64,
        phase_id: u64,
        amount: u64,
    ) acquires EditionStore {
        assert!(amount > 0, E_INVALID_AMOUNT);

        let store = borrow_store_mut();
        let edition = find_edition_mut(store, edition_id);

        assert!(!edition.paused, E_EDITION_PAUSED);

        // Check supply tổng edition
        if (edition.max_supply > 0) {
            assert!(
                edition.minted + amount <= edition.max_supply,
                E_SUPPLY_REACHED
            );
        };

        // Lấy phase & check phase live
        let phase_ref = LaunchpadTypes::find_phase_mut(&mut edition.phases, phase_id);
        let now = timestamp::now_seconds();
        let status = LaunchpadTypes::phase_status(phase_ref, now);
        assert!(
            status == LaunchpadTypes::phase_status_live(),
            E_PHASE_NOT_LIVE
        );

        // Check supply theo phase
        if (phase_ref.max_total_mint > 0) {
            assert!(
                phase_ref.minted + amount <= phase_ref.max_total_mint,
                E_SUPPLY_REACHED
            );
        };

        let buyer_addr = signer::address_of(buyer);
        let total_price = phase_ref.price * amount;

        // Thanh toán: platform fee + payout cho creator
        Fees::distribute_simple(
            buyer,
            edition.payment_metadata_addr,
            total_price,
            edition.creator,
        );

        // Mint NFT cho buyer
        let i = 0;
        while (i < amount) {
            NftCollection::mint_edition_nft(
                edition.collection_addr,
                buyer_addr,
                &edition.media_uri,
            );
            i = i + 1;
        };

        // Cập nhật thống kê
        edition.minted = edition.minted + amount;
        LaunchpadTypes::increase_phase_minted(phase_ref, amount);
    }

    /// View: 1 edition cụ thể
    #[view]
    public fun get_edition_view(
        edition_id: u64,
    ): EditionView acquires EditionStore {
        let store = borrow_store();
        let edition = find_edition(store, edition_id);
        let now = timestamp::now_seconds();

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
            collection_addr: edition.collection_addr,
            title: edition.title,
            description: edition.description,
            media_uri: edition.media_uri,
            max_supply: edition.max_supply,
            minted: edition.minted,
            reserved_for_creator: edition.reserved_for_creator,
            payment_metadata_addr: edition.payment_metadata_addr,
            phases: phase_views,
            paused: edition.paused,
        }
    }

    /// View: tất cả edition theo creator (dùng cho dashboard của creator)
    #[view]
    public fun get_editions_by_creator(
        creator: address,
    ): vector<EditionView> acquires EditionStore {
        let store = borrow_store();
        let now = timestamp::now_seconds();

        let result = vector::empty<EditionView>();
        let i = 0;
        let len = vector::length(&store.editions);
        while (i < len) {
            let e = vector::borrow(&store.editions, i);
            if (e.creator == creator) {
                let phase_views = vector::empty<LaunchpadTypes::PhaseView>();
                let j = 0;
                let phases_len = vector::length(&e.phases);
                while (j < phases_len) {
                    let p = vector::borrow(&e.phases, j);
                    let v = LaunchpadTypes::phase_to_view(p, now);
                    vector::push_back(&mut phase_views, v);
                    j = j + 1;
                };

                let view = EditionView {
                    id: e.id,
                    creator: e.creator,
                    collection_addr: e.collection_addr,
                    title: e.title,
                    description: e.description,
                    media_uri: e.media_uri,
                    max_supply: e.max_supply,
                    minted: e.minted,
                    reserved_for_creator: e.reserved_for_creator,
                    payment_metadata_addr: e.payment_metadata_addr,
                    phases: phase_views,
                    paused: e.paused,
                };
                vector::push_back(&mut result, view);
            };
            i = i + 1;
        };
        result
    }
}
