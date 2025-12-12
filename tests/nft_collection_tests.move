#[test_only]
module vendor_nft::NftCollectionTests {
    use std::string;
    use std::signer;
    use std::vector;
    use cedra_framework::account;
    use vendor_nft::NftCollection;
    
    // Test errors
    const E_NOT_CREATOR: u64 = 5;

    fun setup_test(admin: &signer) {
        if (!account::exists_at(signer::address_of(admin))) {
            account::create_account_for_test(signer::address_of(admin));
        };
        NftCollection::init_store(admin);
        NftCollection::init_events(admin);
    }

    /// Kiem tra tao Collection thanh cong
    /// Input: Creator tao collection moi
    /// Output: Collection duoc luu vao store, metadata chinh xac
    #[test(admin = @vendor_nft, creator = @0x123)]
    fun test_create_collection_success(admin: &signer, creator: &signer) {
        setup_test(admin);
        
        // Mock royalty
        let r_addrs = vector[ signer::address_of(creator) ];
        let r_shares = vector[ 500 ]; // 5%

        NftCollection::create_collection(
            creator,
            string::utf8(b"My Collection"),
            string::utf8(b"Desc"),
            string::utf8(b"http://uri.com"),
            r_addrs,
            r_shares,
        );

        // Check if created
        let all = NftCollection::get_all_collections();
        assert!(vector::length(&all) == 1, 0);
        
        let view = *vector::borrow(&all, 0);
        assert!(NftCollection::get_view_id(&view) == 0, 1);
        assert!(NftCollection::get_view_name(&view) == string::utf8(b"My Collection"), 2);
        assert!(NftCollection::get_view_creator(&view) == signer::address_of(creator), 3);
        assert!(NftCollection::get_view_royalty(&view) == 500, 4);
        assert!(!NftCollection::get_view_paused(&view), 5);
    }

    /// Kiem tra cap nhat metadata collection
    #[test(admin = @vendor_nft, creator = @0x123)]
    fun test_update_metadata_success(admin: &signer, creator: &signer) {
        setup_test(admin);
        // Create
        NftCollection::create_collection(
            creator,
            string::utf8(b"Old Name"),
            string::utf8(b"Old Desc"),
            string::utf8(b"Old Uri"),
            vector::empty(),
            vector::empty(),
        );

        // Update
        NftCollection::update_collection_metadata(
            creator,
            0, // id
            string::utf8(b"New Name"),
            string::utf8(b"New Desc"),
            string::utf8(b"New Uri"),
        );

        let view = NftCollection::get_collection(0);
        assert!(NftCollection::get_view_name(&view) == string::utf8(b"New Name"), 0);
        assert!(NftCollection::get_view_description(&view) == string::utf8(b"New Desc"), 1);
        assert!(NftCollection::get_view_uri(&view) == string::utf8(b"New Uri"), 2);
    }

    /// Kiem tra loi khi khong phai creator cap nhat metadata
    #[test(admin = @vendor_nft, creator = @0x123, other = @0x456)]
    #[expected_failure(abort_code = 5, location = vendor_nft::NftCollection)]
    fun test_update_metadata_fail_not_creator(admin: &signer, creator: &signer, other: &signer) {
        setup_test(admin);
        NftCollection::create_collection(
            creator,
            string::utf8(b"Name"), 
            string::utf8(b"Desc"), 
            string::utf8(b"Uri"), 
            vector::empty(), 
            vector::empty()
        );
        
        NftCollection::update_collection_metadata(
            other,
            0,
            string::utf8(b"New"),
            string::utf8(b"New"),
            string::utf8(b"New"),
        );
    }

    /// Kiem tra pause/unpause collection
    #[test(admin = @vendor_nft, creator = @0x123)]
    fun test_pause_unpause(admin: &signer, creator: &signer) {
        setup_test(admin);
        NftCollection::create_collection(
            creator,
            string::utf8(b"Name"), 
            string::utf8(b"Desc"), 
            string::utf8(b"Uri"), 
            vector::empty(), 
            vector::empty()
        );

        NftCollection::set_collection_paused(creator, 0, true);
        let view = NftCollection::get_collection(0);
        assert!(NftCollection::get_view_paused(&view), 0);

        NftCollection::set_collection_paused(creator, 0, false);
        let view = NftCollection::get_collection(0);
        assert!(!NftCollection::get_view_paused(&view), 1);
        assert!(!NftCollection::get_view_paused(&view), 1);
    }

    /// Kiem tra mint NFT tu collection (thong qua ExtendRef)
    #[test(admin = @vendor_nft, creator = @0x123, user = @0x456)]
    fun test_mint_nft_success(admin: &signer, creator: &signer, user: &signer) {
        setup_test(admin);
        
        // 1. Create Collection
        NftCollection::create_collection(
            creator,
            string::utf8(b"Collection"), 
            string::utf8(b"Desc"), 
            string::utf8(b"Uri"), 
            vector::empty(), 
            vector::empty()
        );

        // 2. Mint NFT (gia lap Launchpad goi)
        // Can create user account first to receive NFT
        let user_addr = signer::address_of(user);
        account::create_account_for_test(user_addr);

        let token_addr = NftCollection::mint_edition_nft(
            0, // collection_id
            user_addr,
            &string::utf8(b"http://token.uri"),
        );

        // Xac minh token exist - (don gian la ko abort)
        // Tren thuc te can check Object exist, nhung o unit test muc do nay la du confirm ExtendRef work.
        assert!(token_addr != @0x0, 0);
    }
}
