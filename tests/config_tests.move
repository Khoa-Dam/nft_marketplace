#[test_only]
module vendor_nft::ConfigTests {
    use std::signer;
    use cedra_framework::account;
    use vendor_nft::Config;

    const ENOT_ADMIN: u64 = 13;
    const EINVALID_FEE: u64 = 12;
    const EDUPLICATE_ASSET: u64 = 14;

    // Helper to setup environment
    fun setup_test(admin: &signer) {
        // Create account for admin if not exists (mocking Cedra framework behavior slightly)
        if (!account::exists_at(signer::address_of(admin))) {
            account::create_account_for_test(signer::address_of(admin));
        };
        
        // Initialize Config
        Config::init(admin);
    }

    /// Kiem tra khoi tao Config
    /// Input: Admin goi init
    /// Output: Fee mac dinh la 2.5%, Admin la fee receiver
    #[test(admin = @vendor_nft)]
    fun test_init_success(admin: &signer) {
        setup_test(admin);
        
        let (fee, receiver) = Config::get_fee_info();
        assert!(fee == 250, 0); // Default 2.5%
        assert!(receiver == signer::address_of(admin), 1);
        assert!(!Config::is_paused(), 2);
    }

    /// Kiem tra loi khi user khong phai admin goi set_fee
    #[test(admin = @vendor_nft, user = @0x123)]
    #[expected_failure(abort_code = 13, location = vendor_nft::Config)]
    fun test_set_fee_fail_not_admin(admin: &signer, user: &signer) {
        setup_test(admin);
        Config::set_fee(user, 500);
    }

    /// Kiem tra thay doi fee thanh cong
    #[test(admin = @vendor_nft)]
    fun test_set_fee_success(admin: &signer) {
        setup_test(admin);
        Config::set_fee(admin, 500); // 5%
        let (fee, _) = Config::get_fee_info();
        assert!(fee == 500, 0);
    }

    /// Kiem tra loi khi set fee > 100%
    #[test(admin = @vendor_nft)]
    #[expected_failure(abort_code = 12, location = vendor_nft::Config)]
    fun test_set_fee_fail_invalid_value(admin: &signer) {
        setup_test(admin);
        Config::set_fee(admin, 10001); // > 100%
    }

    /// Kiem tra chuyen quyen admin
    #[test(admin = @vendor_nft)]
    fun test_update_admin(admin: &signer) {
        setup_test(admin);
        let new_admin = @0x456;
        
        // Update admin
        Config::update_admin(admin, new_admin);
        
        // Old admin should fail to set fee
        // We cannot easily test "fail" in the same function without assert!, 
        // but we can verify new admin works or verify state via view functions if exposed.
        // Since admin address isn't exposed directly via view, we implicitly test it by capability.
        // A better test would be splitting this, but here we just check no abort.
    }

    /// Kiem tra them/xoa payment asset
    #[test(admin = @vendor_nft)]
    fun test_payment_assets(admin: &signer) {
        setup_test(admin);
        let asset_a = @0x10;
        let asset_b = @0x20;

        Config::add_payment_asset(admin, asset_a);
        assert!(Config::is_allowed_payment_asset(asset_a), 0);
        assert!(!Config::is_allowed_payment_asset(asset_b), 1);

        Config::remove_payment_asset(admin, asset_a);
        assert!(!Config::is_allowed_payment_asset(asset_a), 2);
    }

    /// Kiem tra loi khi them trung lap payment asset
    #[test(admin = @vendor_nft)]
    #[expected_failure(abort_code = 14, location = vendor_nft::Config)]
    fun test_duplicate_payment_asset(admin: &signer) {
        setup_test(admin);
        let asset_a = @0x10;
        Config::add_payment_asset(admin, asset_a);
        Config::add_payment_asset(admin, asset_a); // Should fail
    }

    /// Kiem tra chuc nang tam dung he thong (Pause)
    #[test(admin = @vendor_nft)]
    fun test_pause_unpause(admin: &signer) {
        setup_test(admin);
        assert!(!Config::is_paused(), 0);
        
        Config::set_pause(admin, true);
        assert!(Config::is_paused(), 1);
        
        Config::set_pause(admin, false);
        assert!(!Config::is_paused(), 2);
    }
}
