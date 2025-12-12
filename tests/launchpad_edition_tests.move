#[test_only]
module vendor_nft::LaunchpadEditionTests {
    use std::string;
    use std::signer;
    use std::vector;
    use std::timestamp;
    use cedra_framework::account;
    use cedra_framework::fungible_asset::{Self, BurnRef, MintRef, TransferRef, Metadata};
    use cedra_framework::primary_fungible_store;
    use cedra_framework::object::{Self, Object};
    
    use vendor_nft::LaunchpadEdition;
    use vendor_nft::LaunchpadTypes;
    use vendor_nft::NftCollection; // Need Config also if we init payment
    use vendor_nft::Config;
    use vendor_nft::Fees;

    // ----- Helpers to mock FA/Coin -----
    struct TestMockCoin {}

    struct CoinCapabilities has key {
        burn: BurnRef,
        freeze: TransferRef, // Reuse freeze slot for transfer ref if needed or ignore
        mint: MintRef,
    }

    /// Setup mock FA for payment
    fun setup_coin(admin: &signer): Object<Metadata> {
        let constructor_ref = object::create_named_object(admin, b"TestCoin");
        primary_fungible_store::create_primary_store_enabled_fungible_asset(
            &constructor_ref,
            std::option::none(),
            string::utf8(b"Test Coin"),
            string::utf8(b"TEST"),
            8,
            string::utf8(b""),
            string::utf8(b""),
        );

        let mint = fungible_asset::generate_mint_ref(&constructor_ref);
        let burn = fungible_asset::generate_burn_ref(&constructor_ref);
        let freeze = fungible_asset::generate_transfer_ref(&constructor_ref);

        move_to(admin, CoinCapabilities { burn, freeze: freeze, mint });
        
        object::object_from_constructor_ref(&constructor_ref)
    }

    fun mint_coin(admin: &signer, to: address, amount: u64) acquires CoinCapabilities {
        let caps = borrow_global<CoinCapabilities>(signer::address_of(admin));
        let coins = fungible_asset::mint(&caps.mint, amount);
        primary_fungible_store::deposit(to, coins);
    }

    // ----- Setup Env -----
    fun setup_env(admin: &signer) {
        let addr = signer::address_of(admin);
        if (!account::exists_at(addr)) {
            account::create_account_for_test(addr);
        };
        
        // Modules init
        if (!account::exists_at(@0x1)) {
            account::create_account_for_test(@0x1);
        };
        let framework_signer = account::create_signer_for_test(@0x1);
        timestamp::set_time_has_started_for_testing(&framework_signer);
        
        Config::init(admin);
        
        // Fee configs
        Config::set_fee(admin, 500); // 5%

        // Init Collection & Launchpad
        NftCollection::init_store(admin);
        NftCollection::init_events(admin);
        LaunchpadEdition::init_store(admin);
        LaunchpadEdition::init_events(admin);
    }

    #[test(admin = @vendor_nft, creator = @0x10)]
    fun test_create_edition_success(admin: &signer, creator: &signer) {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);

        // Make collection
        NftCollection::create_collection(
            creator, 
            string::utf8(b"Coll"), 
            string::utf8(b""), 
            string::utf8(b""), 
            vector::empty(), 
            vector::empty()
        );

        // Create Edition
        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator,
            0, // Collection Id
            string::utf8(b"Edition 1"),
            string::utf8(b"Desc"),
            string::utf8(b"Uri"),
            100, // Max supply
            10,  // Reserved
            coin_addr,
            string::utf8(b"Public"), // phase_label
            100, // phase_price
            now, // start
            now + 1000, // end
            100, // max_total
            10, // max_per_wallet
            false, // whitelist_only
            LaunchpadTypes::phase_kind_normal(), // kind
        );

        let view = LaunchpadEdition::get_edition(0);
        assert!(LaunchpadEdition::get_view_title(&view) == string::utf8(b"Edition 1"), 0);
        assert!(LaunchpadEdition::get_view_price(&view, 0) == 100, 1);
        assert!(LaunchpadEdition::get_view_reserved(&view) == 10, 2);
    }

    #[test(admin = @vendor_nft, creator = @0x10, buyer = @0x20)]
    fun test_mint_success(admin: &signer, creator: &signer, buyer: &signer) acquires CoinCapabilities {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);

        // Mint coin to buyer
        let buyer_addr = signer::address_of(buyer);
        account::create_account_for_test(buyer_addr);
        mint_coin(admin, buyer_addr, 10000); 

        // Init Collection & Edition
        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());
        
        // Create Edition
        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator,
            0,
            string::utf8(b"E"),
            string::utf8(b""),
            string::utf8(b""),
            100,
            0, // No reserve
            coin_addr,
            string::utf8(b"Public"), 100, now, now + 1000, 50, 5, false, 0
        );

        // Mint
        LaunchpadEdition::mint_edition(buyer, 0, 0, 2); // mint 2

        let view = LaunchpadEdition::get_edition(0);
        assert!(LaunchpadEdition::get_view_minted(&view) == 2, 0);

        // Check balances
        // Total cost = 2 * 100 = 200.
        // Fee 5% = 10. Platform get 10. Creator get 190.
        let platform_bal = primary_fungible_store::balance(signer::address_of(admin), coin);
        let creator_bal = primary_fungible_store::balance(signer::address_of(creator), coin);
        
        assert!(platform_bal == 10, 1);
        assert!(creator_bal == 190, 2);
    }

    #[test(admin = @vendor_nft, creator = @0x10)]
    #[expected_failure(abort_code = 107, location = vendor_nft::LaunchpadEdition)] 
    fun test_mint_fail_upcoming(admin: &signer, creator: &signer) {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);
        
        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());

        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator, 0, string::utf8(b"E"), string::utf8(b""), string::utf8(b""), 100, 0, coin_addr, 
            string::utf8(b"P"), 100, now + 100, now + 200, 10, 1, false, 0
        );

        // Should fail
        LaunchpadEdition::mint_edition(creator, 0, 0, 1);
    }

    #[test(admin = @vendor_nft, creator = @0x10)]
    fun test_mint_reserve_success(admin: &signer, creator: &signer) {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);
        
        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());

        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator,
            0,
            string::utf8(b"E"),
            string::utf8(b""),
            string::utf8(b""),
            100,
            10, // Reserve 10
            coin_addr,
            string::utf8(b"P"), 100, now, now + 1000, 100, 10, false, 0
        );

        // Creator mint reserve
        LaunchpadEdition::mint_from_reserve(creator, 0, 5);
        
        let view = LaunchpadEdition::get_edition(0);
        assert!(LaunchpadEdition::get_view_minted(&view) == 5, 0);
        assert!(LaunchpadEdition::get_view_reserve_minted(&view) == 5, 1);
    }

    #[test(admin = @vendor_nft, creator = @0x10)]
    #[expected_failure(abort_code = 106, location = vendor_nft::LaunchpadEdition)] 
    fun test_mint_reserve_fail_limit(admin: &signer, creator: &signer) {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);

        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());

        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator, 0, string::utf8(b"E"), string::utf8(b""), string::utf8(b""), 100, 5, coin_addr, 
            string::utf8(b"P"), 100, now, now + 1000, 10, 6, false, 0
        );

        // Allow 5, try 6
        LaunchpadEdition::mint_from_reserve(creator, 0, 6);
    }

    #[test(admin = @vendor_nft, creator = @0x10, buyer = @0x20)]
    fun test_mint_whitelist_success(admin: &signer, creator: &signer, buyer: &signer) acquires CoinCapabilities {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);

        // Mint coin for buyer
        let buyer_addr = signer::address_of(buyer);
        account::create_account_for_test(buyer_addr);
        mint_coin(admin, buyer_addr, 1000); 

        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());

        // Create with WL=true
        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator, 0, string::utf8(b"E"), string::utf8(b""), string::utf8(b""), 100, 0, coin_addr, 
            string::utf8(b"WL"), 100, now, now + 1000, 10, 1, true, 0
        );
        
        // Add to WL
        let users = vector::empty();
        vector::push_back(&mut users, buyer_addr);
        LaunchpadEdition::add_to_whitelist(creator, 0, users);

        LaunchpadEdition::mint_edition(buyer, 0, 0, 1);
        
        let view = LaunchpadEdition::get_edition(0);
        assert!(LaunchpadEdition::get_view_minted(&view) == 1, 0);
    }

    #[test(admin = @vendor_nft, creator = @0x10, buyer = @0x20)]
    #[expected_failure(abort_code = 109, location = vendor_nft::LaunchpadEdition)]
    fun test_mint_whitelist_fail(admin: &signer, creator: &signer, buyer: &signer) acquires CoinCapabilities {
        setup_env(admin);
        let coin = setup_coin(admin);
        let coin_addr = object::object_address(&coin);
        Config::add_payment_asset(admin, coin_addr);

        // Mint coin for buyer
        let buyer_addr = signer::address_of(buyer);
        account::create_account_for_test(buyer_addr);
        mint_coin(admin, buyer_addr, 1000); 

        NftCollection::create_collection(creator, string::utf8(b"C"), string::utf8(b""), string::utf8(b""), vector::empty(), vector::empty());

        // Create with WL=true
        let now = timestamp::now_seconds();
        LaunchpadEdition::create_edition_launch(
            creator, 0, string::utf8(b"E"), string::utf8(b""), string::utf8(b""), 100, 0, coin_addr, 
            string::utf8(b"WL"), 100, now, now + 1000, 10, 1, true, 0
        );
        
        // Do NOT add to WL
        // LaunchpadEdition::add_to_whitelist(...)

        LaunchpadEdition::mint_edition(buyer, 0, 0, 1);
    }
}
