#[test_only]
module vendor_nft::RoyaltyTests {
    use std::vector;
    use vendor_nft::Royalty;

    const E_INVALID_SHARES: u64 = 1;

    /// Kiem tra tao Royalty thanh cong
    /// Input: 2 dia chi, 2 share (5% + 2.5%)
    /// Output: Tong bps phai la 750 (7.5%)
    #[test]
    fun test_new_royalty_success() {
        let addrs = vector[ @0x1, @0x2 ];
        let shares = vector[ 500, 250 ]; // 5% + 2.5% = 7.5%

        let r = Royalty::new_royalty(addrs, shares);
        assert!(Royalty::total_bps(&r) == 750, 0);
    }

    /// Kiem tra tao Royalty rong (0%)
    #[test]
    fun test_new_royalty_empty_success() {
        let addrs = vector::empty();
        let shares = vector::empty();
        let r = Royalty::new_royalty(addrs, shares);
        assert!(Royalty::total_bps(&r) == 0, 0);
    }

    /// Kiem tra loi khi so luong dia chi va share khong khop
    #[test]
    #[expected_failure(abort_code = 1, location = vendor_nft::Royalty)]
    fun test_new_royalty_fail_length_mismatch() {
        let addrs = vector[ @0x1 ];
        let shares = vector[ 500, 250 ];
        Royalty::new_royalty(addrs, shares);
    }

    /// Kiem tra loi khi share = 0 (khong cho phep recipient nhan 0%)
    #[test]
    #[expected_failure(abort_code = 1, location = vendor_nft::Royalty)]
    fun test_new_royalty_fail_zero_share() {
        let addrs = vector[ @0x1 ];
        let shares = vector[ 0 ];
        Royalty::new_royalty(addrs, shares);
    }

    /// Kiem tra loi khi tong share > 100% (10000 bps)
    #[test]
    #[expected_failure(abort_code = 1, location = vendor_nft::Royalty)]
    fun test_new_royalty_fail_total_gt_100_percent() {
        let addrs = vector[ @0x1 ];
        let shares = vector[ 10001 ];
        Royalty::new_royalty(addrs, shares);
    }

    /// Kiem tra tinh toan gia tri royalty
    /// Input: Gross 1000, Fee 7.5%
    /// Output: Royalty 75, Seller nhan 925
    #[test]
    fun test_compute_royalty_amount() {
        let addrs = vector[ @0x1, @0x2 ];
        let shares = vector[ 500, 250 ]; // 7.5%
        let r = Royalty::new_royalty(addrs, shares);

        let gross = 1000;
        // Royalty = 1000 * 750 / 10000 = 75
        let (royalty_amt, seller_amt) = Royalty::compute_royalty_amount(gross, &r);
        
        assert!(royalty_amt == 75, 0);
        assert!(seller_amt == 925, 1);
    }

    /// Kiem tra tinh toan voi gia tri 0
    #[test]
    fun test_compute_royalty_amount_zero() {
        let addrs = vector[ @0x1 ];
        let shares = vector[ 500 ];
        let r = Royalty::new_royalty(addrs, shares);

        let gross = 0;
        let (royalty_amt, seller_amt) = Royalty::compute_royalty_amount(gross, &r);
        
        assert!(royalty_amt == 0, 0);
        assert!(seller_amt == 0, 1);
    }
}
