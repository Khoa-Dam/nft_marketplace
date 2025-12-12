module vendor_nft::LaunchpadTypes {
    use std::string::String;
    use std::vector;

    /// Loai phase ({kind})
    const PHASE_KIND_NORMAL: u8 = 0;
    const PHASE_KIND_TREASURY: u8 = 1;

    /// Trang thai phase (dung cho View / FE)
    const PHASE_STATUS_UPCOMING: u8 = 0;
    const PHASE_STATUS_LIVE: u8 = 1;
    const PHASE_STATUS_ENDED: u8 = 2;
    const PHASE_STATUS_PAUSED: u8 = 3;

    /// Loi khi khong tim thay phase
    const E_PHASE_NOT_FOUND: u64 = 900;

    /// 1 phase mint (Whitelist, OG, Contributor, Public...)
    ///
    /// Dung chung cho ca Edition va Drop.
    public struct Phase has copy, drop, store {
        /// Id phase trong edition/drop (0,1,2,...)
        id: u64,
        /// Ten phase hien thi (VD: "Whitelist", "Public")
        label: String,

        /// Thoi gian bat dau (UNIX timestamp giay)
        start_time: u64,
        /// Thoi gian ket thuc
        end_time: u64,
        /// Gia mint 1 NFT trong phase (theo token thanh toan)
        price: u64,

        /// Gioi han tong mint trong phase (0 = khong gioi han)
        max_total_mint: u64,
        /// Gioi han per vi (0 = khong gioi han, co the chi dung off-chain)
        max_per_wallet: u64,

        /// true = phase chi danh cho vi whitelist
        whitelist_only: bool,
        /// Loai phase: 0 = normal, 1 = treasury...
        kind: u8,
        /// true = phase bi tam dung
        paused: bool,

        /// So NFT da mint thong qua phase nay
        minted: u64,
    }

    /// View struct cho Phase (dung tra ve cho FE)
    public struct PhaseView has copy, drop, store {
        id: u64,
        label: String,
        status: u8,
        price: u64,
        start_time: u64,
        end_time: u64,
        max_total_mint: u64,
        max_per_wallet: u64,
        whitelist_only: bool,
        kind: u8,
        minted: u64,
    }

    public fun get_view_id(view: &PhaseView): u64 { view.id }
    public fun get_view_status(view: &PhaseView): u8 { view.status }
    public fun get_view_price(view: &PhaseView): u64 { view.price }

    /// Tao 1 Phase moi tu tham so (dung trong LaunchpadEdition / LaunchpadDrop)
    public fun new_phase(
        id: u64,
        label: String,
        start_time: u64,
        end_time: u64,
        price: u64,
        max_total_mint: u64,
        max_per_wallet: u64,
        whitelist_only: bool,
        kind: u8,
    ): Phase {
        Phase {
            id,
            label,
            start_time,
            end_time,
            price,
            max_total_mint,
            max_per_wallet,
            whitelist_only,
            kind,
            paused: false,
            minted: 0,
        }
    }

    /// Tinh trang thai phase tai thoi diem now
    public fun phase_status(p: &Phase, now: u64): u8 {
        if (p.paused) {
            return PHASE_STATUS_PAUSED;
        };
        if (now < p.start_time) {
            return PHASE_STATUS_UPCOMING;
        };
        if (now > p.end_time) {
            return PHASE_STATUS_ENDED;
        };
        if (p.max_total_mint > 0 && p.minted >= p.max_total_mint) {
            return PHASE_STATUS_ENDED;
        };
        PHASE_STATUS_LIVE
    }

    /// Convert Phase -> PhaseView (cho FE)
    public fun phase_to_view(p: &Phase, now: u64): PhaseView {
        let status = phase_status(p, now);
        PhaseView {
            id: p.id,
            label: p.label,
            status,
            price: p.price,
            start_time: p.start_time,
            end_time: p.end_time,
            max_total_mint: p.max_total_mint,
            max_per_wallet: p.max_per_wallet,
            whitelist_only: p.whitelist_only,
            kind: p.kind,
            minted: p.minted,
        }
    }

    /// Tim phase (mutable) theo id trong vector
    public fun find_phase_mut(
        phases: &mut vector<Phase>,
        phase_id: u64,
    ): &mut Phase {
        let i = 0;
        let len = vector::length(phases);
        while (i < len) {
            let p_ref = vector::borrow_mut(phases, i);
            if (p_ref.id == phase_id) {
                return p_ref
            };
            i = i + 1;
        };
        abort E_PHASE_NOT_FOUND
    }

    /// Tim phase (immutable) theo id
    public fun find_phase(
        phases: &vector<Phase>,
        phase_id: u64,
    ): &Phase {
        let i = 0;
        let len = vector::length(phases);
        while (i < len) {
            let p_ref = vector::borrow(phases, i);
            if (p_ref.id == phase_id) {
                return p_ref
            };
            i = i + 1;
        };
        abort E_PHASE_NOT_FOUND
    }

    /// Cong them so luong minted cho 1 phase (dung sau khi mint)
    public fun increase_phase_minted(
        p: &mut Phase,
        delta: u64,
    ) {
        p.minted = p.minted + delta;
    }

    /// Cac hang so neu FE can (import qua module)
    public fun phase_kind_normal(): u8 { PHASE_KIND_NORMAL }
    public fun phase_kind_treasury(): u8 { PHASE_KIND_TREASURY }

    public fun phase_status_upcoming(): u8 { PHASE_STATUS_UPCOMING }
    public fun phase_status_live(): u8 { PHASE_STATUS_LIVE }
    public fun phase_status_ended(): u8 { PHASE_STATUS_ENDED }
    public fun phase_status_paused(): u8 { PHASE_STATUS_PAUSED }

    // Getters for LaunchpadEdition
    public fun get_price(p: &Phase): u64 { p.price }
    public fun get_max_total_mint(p: &Phase): u64 { p.max_total_mint }
    public fun get_minted(p: &Phase): u64 { p.minted }
    public fun is_whitelist_only(p: &Phase): bool { p.whitelist_only }
}
