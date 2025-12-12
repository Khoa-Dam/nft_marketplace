module vendor_nft::Listings {
    use std::signer;
    use std::vector;
    use std::event;
    use cedra_framework::account;
    use cedra_framework::object::{Self, Object, ExtendRef};
    use cedra_framework::fungible_asset::Metadata;
    use cedra_token_objects::token;

    use vendor_nft::Config;
    use vendor_nft::Fees;
    use vendor_nft::Royalty;
    use vendor_nft::NftCollection;

    struct Listing has key {
        /// Id listing noi bo (Config::next_listing_id)
        id: u64,
        /// Nguoi ban
        seller: address,
        /// Object token dang ban (dang duoc giu boi Listing object nay)
        token_obj: Object<token::Token>,
        /// Gia ban
        price: u64,
        /// ExtendRef cua Listing object (de transfer token di)
        extend_ref: ExtendRef,
        /// Metadata token thanh toan (neu ho tro nhieu loai token)
        payment_metadata_addr: address,
    }

    /// Event khi tao listing
    struct ListingListedEvent has copy, drop, store {
        id: u64,
        seller: address,
        token_addr: address,
        price: u64,
    }

    /// Event khi mua listing
    struct ListingPurchasedEvent has copy, drop, store {
        id: u64,
        buyer: address,
        seller: address,
        token_addr: address,
        price: u64,
    }

    /// Event khi huy listing
    struct ListingCancelledEvent has copy, drop, store {
        id: u64,
        seller: address,
        token_addr: address,
    }

    struct ListingEvents has key {
        listed: event::EventHandle<ListingListedEvent>,
        purchased: event::EventHandle<ListingPurchasedEvent>,
        cancelled: event::EventHandle<ListingCancelledEvent>,
    }

    const E_NOT_SELLER: u64 = 1;
    const E_LISTING_NOT_FOUND: u64 = 2;
    const E_INVALID_PRICE: u64 = 3;
    const E_NOT_INITIALIZED: u64 = 4;
    const E_MARKET_PAUSED: u64 = 5;

    fun addr(): address {
        @vendor_nft
    }

    public entry fun init_events(admin: &signer) {
        let a = signer::address_of(admin);
        if (!exists<ListingEvents>(a)) {
            move_to(admin, ListingEvents {
                listed: account::new_event_handle<ListingListedEvent>(admin),
                purchased: account::new_event_handle<ListingPurchasedEvent>(admin),
                cancelled: account::new_event_handle<ListingCancelledEvent>(admin),
            });
        }
    }

    /// Tao listing moi: chuyen token vao object moi do module quan ly
    public entry fun list_token(
        seller: &signer,
        token_addr: address,
        price: u64,
        payment_metadata_addr: address,
    ) acquires ListingEvents {
        assert!(!Config::is_paused(), E_MARKET_PAUSED);
        assert!(price > 0, E_INVALID_PRICE);

        let seller_addr = signer::address_of(seller);
        let token_obj = object::address_to_object<token::Token>(token_addr);

        // TODO: check token owner is seller (Cedra Token logic handles this on transfer usually)

        let listing_id = Config::next_listing_id();

        // Tao object listing de giu token (Escrow)
        // Seller tao object listing -> transfer token vao do -> khoa quyen
        // De don gian: ta dung `object::create_object` tu seller, 
        // nhung de module quan ly duoc, ta can `object::create_sticky_object` hoac tuong tu?
        // Cach don gian nhat cho Marketplace V2: Module la owner cua listing object.
        // Tuy nhien, module `vendor_nft` la 1 account.
        
        // Giai phap: Tao 1 object moi tu seller, sau do transfer ownership cho vendor_nft? 
        // Hay dung ExtendRef?
        
        // Pattern dung: Tao Object tu guid cua seller, lay ExtendRef, 
        // sau do transfer token vao object do.

        let constructor_ref = object::create_object(seller_addr);
        let extend_ref = object::generate_extend_ref(&constructor_ref);
        let listing_signer = object::generate_signer(&constructor_ref);
        let listing_addr = signer::address_of(&listing_signer);

        // Transfer token vao listing object
        object::transfer(seller, token_obj, listing_addr);

        // Luu resource Listing vao object do
        let listing = Listing {
            id: listing_id,
            seller: seller_addr,
            token_obj,
            price,
            extend_ref,
            payment_metadata_addr,
        };
        move_to(&listing_signer, listing);

        // Emit
        let events = borrow_global_mut<ListingEvents>(addr());
        event::emit_event(&mut events.listed, ListingListedEvent {
            id: listing_id,
            seller: seller_addr,
            token_addr,
            price
        });
    }

    /// Mua listing
    public entry fun purchase(
        buyer: &signer,
        listing_obj_addr: address,
    ) acquires Listing, ListingEvents {
        assert!(!Config::is_paused(), E_MARKET_PAUSED);
        
        // Rut Listing resource ra khoi object (huy listing luon sau khi mua)
        // Luu y: Listing la resource co `key`, de lay no ta can move_from hoac borrow.
        // De hoan tat giao dich mua ban, ta can xoa Listing struct khoi object.
        
        let Listing {
            id: listing_id,
            seller,
            token_obj,
            price,
            extend_ref,
            payment_metadata_addr
        } = move_from<Listing>(listing_obj_addr);

        // 1. Xu ly thanh toan
        // Can lay royalty config cua token. Trong Token V2, royalty gan tren Collection hoac Token.
        // Ta can doc tu Token Object.
        let royalty = Royalty::get_royalty(object::object_address(&token_obj));
        
        // Chia tien
        let (_, _, _) = Fees::split_and_pay_all_with_addr(
            buyer,
            payment_metadata_addr,
            price,
            seller,
            &royalty
        );

        // 2. Tra token cho buyer
        let listing_signer = object::generate_signer_for_extending(&extend_ref);
        let buyer_addr = signer::address_of(buyer);
        object::transfer(&listing_signer, token_obj, buyer_addr);

        // 3. Emit
        let events = borrow_global_mut<ListingEvents>(addr());
        event::emit_event(&mut events.purchased, ListingPurchasedEvent {
            id: listing_id,
            buyer: buyer_addr,
            seller,
            token_addr: object::object_address(&token_obj),
            price
        });

        // Object listing gio trong rong (khong con resource Listing), no se ton tai vinh vien?
        // Cedra object co `delete` neu duoc phep (delete ref).
        // Neu khong delete duoc thi no la "burnt container". 
        // Voi thiet ke nay, moi listing la 1 object moi -> hoi ton tai nguyen.
        // Tuy nhien day la cach an toan nhat de escrow.
    }

    /// Huy listing
    public entry fun cancel_listing(
        seller: &signer,
        listing_obj_addr: address,
    ) acquires Listing, ListingEvents {
        let Listing {
            id: listing_id,
            seller: stored_seller,
            token_obj,
            price: _,
            extend_ref,
            payment_metadata_addr: _
        } = move_from<Listing>(listing_obj_addr);

        let seller_addr = signer::address_of(seller);
        assert!(seller_addr == stored_seller, E_NOT_SELLER);

        // Tra token ve cho seller
        let listing_signer = object::generate_signer_for_extending(&extend_ref);
        object::transfer(&listing_signer, token_obj, seller_addr);

        // Emit
        let events = borrow_global_mut<ListingEvents>(addr());
        event::emit_event(&mut events.cancelled, ListingCancelledEvent {
            id: listing_id,
            seller: seller_addr,
            token_addr: object::object_address(&token_obj),
        });
    }
}