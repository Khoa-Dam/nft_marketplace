#[test_only]
module vendor_nft::LaunchpadTypesTests {
    use std::string;
    use std::vector;
    use vendor_nft::LaunchpadTypes;

    /// Kiem tra tao Phase moi
    /// Input: Phase ID 0, thoi gian start 100, end 200
    /// Output: PhaseView status la Live
    #[test]
    fun test_new_phase() {
        let p = LaunchpadTypes::new_phase(
            0,
            string::utf8(b"Whitelist"),
            100,
            200,
            1000,
            500,
            1,
            true,
            LaunchpadTypes::phase_kind_normal(),
        );
        
        let view = LaunchpadTypes::phase_to_view(&p, 150);
        assert!(LaunchpadTypes::get_view_id(&view) == 0, 0);
        assert!(LaunchpadTypes::get_view_status(&view) == LaunchpadTypes::phase_status_live(), 1);
    }

    /// Kiem tra trang thai Upcoming (chua den gio start)
    #[test]
    fun test_phase_status_upcoming() {
        let p = LaunchpadTypes::new_phase(0, string::utf8(b""), 100, 200, 0, 0, 0, false, 0);
        assert!(LaunchpadTypes::phase_status(&p, 90) == LaunchpadTypes::phase_status_upcoming(), 0);
    }

    /// Kiem tra trang thai Live (trong thoi gian start -> end)
    #[test]
    fun test_phase_status_live() {
        let p = LaunchpadTypes::new_phase(0, string::utf8(b""), 100, 200, 0, 0, 0, false, 0);
        assert!(LaunchpadTypes::phase_status(&p, 100) == LaunchpadTypes::phase_status_live(), 0);
        assert!(LaunchpadTypes::phase_status(&p, 150) == LaunchpadTypes::phase_status_live(), 1);
        assert!(LaunchpadTypes::phase_status(&p, 200) == LaunchpadTypes::phase_status_live(), 2);
    }

    /// Kiem tra trang thai Ended (qua gio end)
    #[test]
    fun test_phase_status_ended_time() {
        let p = LaunchpadTypes::new_phase(0, string::utf8(b""), 100, 200, 0, 0, 0, false, 0);
        assert!(LaunchpadTypes::phase_status(&p, 201) == LaunchpadTypes::phase_status_ended(), 0);
    }

    /// Kiem tra trang thai Ended (het hang du con thoi gian)
    #[test]
    fun test_phase_status_ended_minted() {
        let max_mint = 10;
        let p = LaunchpadTypes::new_phase(0, string::utf8(b""), 100, 200, 0, max_mint, 0, false, 0);
        
        // Mint qua limit
        LaunchpadTypes::increase_phase_minted(&mut p, 10);
        
        // Van trong thoi gian Live, nhung da het hang
        assert!(LaunchpadTypes::phase_status(&p, 150) == LaunchpadTypes::phase_status_ended(), 0);
    }

    /// Kiem tra tim kiem Phase trong vector
    #[test]
    fun test_find_phase() {
        let phases = vector::empty();
        let p1 = LaunchpadTypes::new_phase(1, string::utf8(b"P1"), 0, 0, 0, 0, 0, false, 0);
        let p2 = LaunchpadTypes::new_phase(2, string::utf8(b"P2"), 0, 0, 0, 0, 0, false, 0);
        
        vector::push_back(&mut phases, p1);
        vector::push_back(&mut phases, p2);

        let found = LaunchpadTypes::find_phase(&phases, 2);
        let found_view = LaunchpadTypes::phase_to_view(found, 0);
        assert!(LaunchpadTypes::get_view_id(&found_view) == 2, 0);
    }

    /// Kiem tra loi khi khong tim thay Phase
    #[test]
    #[expected_failure(abort_code = 900, location = vendor_nft::LaunchpadTypes)]
    fun test_find_phase_fail() {
        let phases = vector::empty();
        LaunchpadTypes::find_phase(&phases, 99);
    }
}
