module vendor_nft::NftCollection {
    use std::signer;
    use std::string::String;
    use std::vector;
    use std::event;
    use std::option;
    use cedra_framework::account;

    use cedra_framework::object::{Self, ExtendRef};
    use cedra_token_objects::collection;
    use cedra_token_objects::token;

    use vendor_nft::Royalty;

    /// Luu thong tin 1 Collection tren marketplace
    ///
    /// Day la config off-chain/on-chain cua san:
    /// - ai la creator
    /// - hien thi ten gi, mo ta gi, banner/cover uri
    /// - chia royalty nhu the nao
    ///
    /// Viec mint NFT that se dung chuan NFT cua Cedra (cedra_token_objects),
    /// module nay se giu `ExtendRef` de co the mint token cho user.
    struct CollectionConfig has drop, store {
        /// Id noi bo cua collection trong marketplace (auto increment)
        id: u64,
        /// Dia chi vi creator cua collection
        creator: address,
        /// Dia chi object collection that su tren chain
        collection_addr: address,
        /// Quyen extend de mint token tu collection nay
        extend_ref: ExtendRef,

        /// Ten hien thi collection (vd: "GuardM Genesis")
        name: String,
        /// Mo ta collection
        description: String,
        /// URI (anh cover / metadata json / link web) cho collection
        uri: String,

        /// Config royalty cho collection
        royalty: Royalty::Royalty,

        /// true = collection dang bi pause (khong cho launchpad/listing moi)
        paused: bool,
    }

    /// View struct tra ve cho FE
    struct CollectionView has copy, drop, store {
        id: u64,
        creator: address,
        name: String,
        description: String,
        uri: String,
        /// Tong % royalty (bps) de FE hien thi (vd: 500 = 5%)
        total_royalty_bps: u64,
        /// Dang pause hay khong
        paused: bool,
    }

    public fun get_view_id(view: &CollectionView): u64 { view.id }
    public fun get_view_creator(view: &CollectionView): address { view.creator }
    public fun get_view_name(view: &CollectionView): String { view.name }
    public fun get_view_description(view: &CollectionView): String { view.description }
    public fun get_view_uri(view: &CollectionView): String { view.uri }
    public fun get_view_royalty(view: &CollectionView): u64 { view.total_royalty_bps }
    public fun get_view_paused(view: &CollectionView): bool { view.paused }

    /// Resource store luu toan bo collection cua san
    struct CollectionStore has key {
        collections: vector<CollectionConfig>,
        next_id: u64,
    }

    /// Event khi tao collection moi (de indexer/FE bat id)
    struct CollectionCreatedEvent has copy, drop, store {
        id: u64,
        creator: address,
    }

    /// Event khi update co ban (pause/unpause, doi uri, ...)
    struct CollectionUpdatedEvent has copy, drop, store {
        id: u64,
        paused: bool,
    }

    /// Resource chua EventHandle cho collection
    struct CollectionEvents has key {
        created: event::EventHandle<CollectionCreatedEvent>,
        updated: event::EventHandle<CollectionUpdatedEvent>,
    }

    const E_STORE_ALREADY_EXISTS: u64 = 1;
    const E_EVENTS_ALREADY_EXISTS: u64 = 2;
    const E_STORE_NOT_INITIALIZED: u64 = 3;
    const E_COLLECTION_NOT_FOUND: u64 = 4;
    const E_NOT_CREATOR: u64 = 5;

    fun addr(): address {
        @vendor_nft
    }

    /// Khoi tao store luu Collection, chi @vendor_nft goi 1 lan
    public entry fun init_store(admin: &signer) {
        let a = signer::address_of(admin);
        assert!(a == addr(), E_STORE_NOT_INITIALIZED);
        assert!(!exists<CollectionStore>(a), E_STORE_ALREADY_EXISTS);

        move_to(
            admin,
            CollectionStore {
                collections: vector::empty<CollectionConfig>(),
                next_id: 0,
            },
        );
    }

    /// Khoi tao event handle cho Collection
    public entry fun init_events(admin: &signer) {
        let a = signer::address_of(admin);
        assert!(a == addr(), E_STORE_NOT_INITIALIZED);
        assert!(!exists<CollectionEvents>(a), E_EVENTS_ALREADY_EXISTS);

        move_to(
            admin,
            CollectionEvents {
                created: account::new_event_handle<CollectionCreatedEvent>(admin),
                updated: account::new_event_handle<CollectionUpdatedEvent>(admin),
            },
        );
    }

    // Helper functions inlined to fix borrow checker errors

    /// Tim 1 collection (mutable) theo id
    fun find_collection_mut(
        store: &mut CollectionStore,
        collection_id: u64,
    ): &mut CollectionConfig {
        let i = 0;
        let len = vector::length(&store.collections);
        while (i < len) {
            let c_ref = vector::borrow_mut(&mut store.collections, i);
            if (c_ref.id == collection_id) {
                return c_ref
            };
            i = i + 1;
        };
        abort E_COLLECTION_NOT_FOUND
    }

    /// Tim 1 collection (immutable) theo id
    fun find_collection(
        store: &CollectionStore,
        collection_id: u64,
    ): &CollectionConfig {
        let i = 0;
        let len = vector::length(&store.collections);
        while (i < len) {
            let c_ref = vector::borrow(&store.collections, i);
            if (c_ref.id == collection_id) {
                return c_ref
            };
            i = i + 1;
        };
        abort E_COLLECTION_NOT_FOUND
    }

    /// Creator tao 1 collection moi + set royalty cho collection
    ///
    /// - name, description, uri: thong tin hien thi
    /// - royalty_addrs, royalty_shares_bps: cau hinh Royalty::Royalty
    ///
    /// Vi du:
    ///   royalty_addrs  = [creator_addr, project_treasury]
    ///   royalty_shares = [700, 300]  // 7% cho creator, 3% cho treasury
    ///
    /// Tra ve: collection_id noi bo (u64) de cac module khac dung (edition, drop, listing).
    public entry fun create_collection(
        creator: &signer,
        name: String,
        description: String,
        uri: String,
        royalty_addrs: vector<address>,
        royalty_shares_bps: vector<u64>,
    ) acquires CollectionStore, CollectionEvents {
        let store = borrow_global_mut<CollectionStore>(addr());
        let events = borrow_global_mut<CollectionEvents>(addr());

        let creator_addr = signer::address_of(creator);

        // 1. Tao "Creator Object" lam trung gian de so huu collection
        // Ly do: De module co the tu dong mint (thong qua ExtendRef cua Creator Object),
        // thay vi phai xin chu ky cua User (which is impossible in auto-mint).
        let creator_obj_constructor = object::create_object(creator_addr);
        let creator_obj_signer = object::generate_signer(&creator_obj_constructor);
        let creator_obj_extend_ref = object::generate_extend_ref(&creator_obj_constructor);

        // 2. Tao Cedra Collection Object (Token V2) boi Creator Object
        let collection_constructor_ref = collection::create_unlimited_collection(
            &creator_obj_signer,
            description,
            name,
            option::none(), 
            uri,
        );
        let collection_addr = object::address_from_constructor_ref(&collection_constructor_ref);
        
        // 3. Tao Royalty config quan ly boi Vendor
        let royalty = Royalty::new_royalty(royalty_addrs, royalty_shares_bps);

        let id = store.next_id;
        store.next_id = id + 1;

        let cfg = CollectionConfig {
            id,
            creator: creator_addr,
            collection_addr,
            extend_ref: creator_obj_extend_ref, // Luu ExtendRef cua Creator Object
            name,
            description,
            uri,
            royalty,
            paused: false,
        };

        vector::push_back(&mut store.collections, cfg);

        // Emit event de FE/indexer lay collection_id
        event::emit_event(
            &mut events.created,
            CollectionCreatedEvent {
                id,
                creator: creator_addr,
            },
        );
    }

    /// Helper Function: Mint NFT cho 1 collection (goi boi Launchpad)
    ///
    /// Yeu cau:
    /// - `collection_id` phai ton tai
    /// - Module nay la owner cua `ExtendRef` nen co quyen mint
    public fun mint_edition_nft(
        collection_id: u64,
        recipient: address,
        uri: &String,
    ): address acquires CollectionStore {
        let store = borrow_global<CollectionStore>(addr());
        // Tim config (immutable)
        let cfg = find_collection(store, collection_id);
        
        // Tao signer tu extend_ref cua collection
        let collection_signer = object::generate_signer_for_extending(&cfg.extend_ref);

        // Mint Token V2
        // Token name ta se de tam la Name #Index hoac tuong tu
        // O day de don gian ta dung luon Name
        let token_constructor_ref = token::create(
            &collection_signer,
            cfg.name, // collection name
            cfg.description,
            cfg.name, // token name (hoac them suffix)
            option::none(),
            *uri,
        );
        
        let token_addr = object::address_from_constructor_ref(&token_constructor_ref);
        let token_obj = object::address_to_object<token::Token>(token_addr);

        // Transfer ve cho recipient
        object::transfer(&collection_signer, token_obj, recipient);
        
        token_addr
    }

    /// Creator co the pause/unpause collection
    ///
    /// Khi paused:
    /// - ban co the chan tao listing moi
    /// - chan mint moi tu launchpad
    public entry fun set_collection_paused(
        creator: &signer,
        collection_id: u64,
        pause: bool,
    ) acquires CollectionStore, CollectionEvents {
        let store = borrow_global_mut<CollectionStore>(addr());
        let events = borrow_global_mut<CollectionEvents>(addr());

        let cfg = find_collection_mut(store, collection_id);
        let creator_addr = signer::address_of(creator);
        assert!(cfg.creator == creator_addr, E_NOT_CREATOR);

        cfg.paused = pause;

        event::emit_event(
            &mut events.updated,
            CollectionUpdatedEvent {
                id: collection_id,
                paused: pause,
            },
        );
    }

    /// Creator co the update thong tin co ban (name, description, uri)
    ///
    /// (Neu ban muon strict hon co the khong cho doi name, chi cho doi description/uri)
    public entry fun update_collection_metadata(
        creator: &signer,
        collection_id: u64,
        new_name: String,
        new_description: String,
        new_uri: String,
    ) acquires CollectionStore {
        let store = borrow_global_mut<CollectionStore>(addr());
        let cfg = find_collection_mut(store, collection_id);

        let creator_addr = signer::address_of(creator);
        assert!(cfg.creator == creator_addr, E_NOT_CREATOR);

        cfg.name = new_name;
        cfg.description = new_description;
        cfg.uri = new_uri;
    }

    /// View helper chuyen CollectionConfig -> CollectionView
    fun to_view(cfg: &CollectionConfig): CollectionView {
        CollectionView {
            id: cfg.id,
            creator: cfg.creator,
            name: cfg.name,
            description: cfg.description,
            uri: cfg.uri,
            total_royalty_bps: Royalty::total_bps(&cfg.royalty),
            paused: cfg.paused,
        }
    }

    // View: lay 1 collection theo id
    #[view]
    public fun get_collection(
        collection_id: u64,
    ): CollectionView acquires CollectionStore {
        let store = borrow_global<CollectionStore>(addr());
        let cfg = find_collection(store, collection_id);
        to_view(cfg)
    }

    // View: lay tat ca collection cua 1 creator (dung cho dashboard creator)
    #[view]
    public fun get_collections_by_creator(
        creator: address,
    ): vector<CollectionView> acquires CollectionStore {
        let store = borrow_global<CollectionStore>(addr());
        let result = vector::empty<CollectionView>();

        let i = 0;
        let len = vector::length(&store.collections);
        while (i < len) {
            let c_ref = vector::borrow(&store.collections, i);
            if (c_ref.creator == creator) {
                let v = to_view(c_ref);
                vector::push_back(&mut result, v);
            };
            i = i + 1;
        };
        result
    }

    // View: lay het tat ca collection tren marketplace (cho tab Explore Collections)
    #[view]
    public fun get_all_collections(): vector<CollectionView> acquires CollectionStore {
        let store = borrow_global<CollectionStore>(addr());
        let result = vector::empty<CollectionView>();

        let i = 0;
        let len = vector::length(&store.collections);
        while (i < len) {
            let c_ref = vector::borrow(&store.collections, i);
            let v = to_view(c_ref);
            vector::push_back(&mut result, v);
            i = i + 1;
        };
        result
    }
}
