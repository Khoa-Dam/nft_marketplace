module vendor_nft::Fees {

    use vendor_nft::Config;
    use vendor_nft::Royalty;

    use cedra_framework::fungible_asset::Metadata;
    use cedra_framework::object::{Self, Object};
    use cedra_framework::primary_fungible_store;

    /// 10_000 = 100%
    const MAX_BPS: u64 = 10_000;

    /// Tinh platform fee theo fee_bps trong GlobalConfig.
    ///
    /// - gross_amount: tong so tien trade (price)
    /// - tra ve (platform_fee, net_after_fee)
    public fun compute_platform_fee(
        gross_amount: u64,
    ): (u64, u64) {
        let (fee_bps, _) = Config::get_fee_info();

        if (gross_amount == 0 || fee_bps == 0) {
            return (0, gross_amount)
        };

        // fee = gross * fee_bps / 10_000
        let fee = gross_amount * fee_bps / MAX_BPS;
        let net = gross_amount - fee;

        (fee, net)
    }

    /// Tinh 3 con so:
    /// - platform_fee: tien san
    /// - royalty_amount: tong tien tra royalty
    /// - seller_amount: tien con lai cho seller
    ///
    /// Flow:
    ///   gross_amount
    ///     -> tru platform_fee
    ///     -> tru royalty_amount
    ///     -> seller_amount
    public fun split_amounts(
        gross_amount: u64,
        royalty: &Royalty::Royalty,
    ): (u64, u64, u64) {
        let (platform_fee, after_fee) = compute_platform_fee(gross_amount);
        let (royalty_amount, seller_amount) =
            Royalty::compute_royalty_amount(after_fee, royalty);

        (platform_fee, royalty_amount, seller_amount)
    }

    /// Helper noi bo: chuyen `amount` FA tu payer -> to.
    ///
    /// Luu y:
    /// - O day minh gia dinh Cedra co helper tuong tu:
    ///   `primary_fungible_store::transfer(payer, metadata, to, amount)`
    /// - Neu API thuc te khac (withdraw/deposit), ban chi can sua logic
    ///   trong ham nay, cac ham con lai giu nguyen interface.
    fun transfer_from_payer(
        payer: &signer,
        asset_metadata: Object<Metadata>,
        to: address,
        amount: u64,
    ) {
        if (amount == 0) {
            return
        };

        // TODO: neu Cedra khong co ham transfer helper,
        // hay thay bang pattern withdraw + deposit theo FA chuan.
        primary_fungible_store::transfer(
            payer,
            asset_metadata,
            to,
            amount,
        );
    }

    /// Flow day du: thu platform fee + tra royalty + tra seller.
    ///
    /// - payer: buyer ky tx
    /// - asset_metadata: Object<Metadata> cua token thanh toan (CEDRA, USDC, ...)
    /// - gross_amount: tong so tien buyer tra (price)
    /// - seller: dia chi vi nguoi ban
    /// - royalty: config Royalty gan voi collection / edition / listing
    ///
    /// Tra ve: (platform_fee, royalty_amount, seller_amount)
    public fun split_and_pay_all(
        payer: &signer,
        asset_metadata: Object<Metadata>,
        gross_amount: u64,
        seller: address,
        royalty: &Royalty::Royalty,
    ): (u64, u64, u64) {
        let (platform_fee, royalty_amount, seller_amount) =
            split_amounts(gross_amount, royalty);

        // 1. Platform fee -> fee_receiver trong GlobalConfig
        let (_, fee_receiver) = Config::get_fee_info();
        transfer_from_payer(payer, asset_metadata, fee_receiver, platform_fee);

        // 2. Royalty -> chia cho nhieu recipients
        Royalty::distribute_royalty(
            payer,
            asset_metadata,
            royalty_amount,
            royalty,
        );

        // 3. Phan con lai -> seller
        transfer_from_payer(payer, asset_metadata, seller, seller_amount);

        (platform_fee, royalty_amount, seller_amount)
    }

    /// Version tien dung tren FE/BE:
    /// - nhan vao `asset_metadata_addr: address` (dia chi metadata object)
    /// - tu convert sang `Object<Metadata>` roi goi `split_and_pay_all`.
    ///
    /// Dung tot voi:
    /// - `Config::allowed_payment_assets: vector<address>`
    /// - `listing.payment_metadata_addr: address`
    public fun split_and_pay_all_with_addr(
        payer: &signer,
        asset_metadata_addr: address,
        gross_amount: u64,
        seller: address,
        royalty: &Royalty::Royalty,
    ): (u64, u64, u64) {
        let metadata: Object<Metadata> =
            object::address_to_object<Metadata>(asset_metadata_addr);

        split_and_pay_all(
            payer,
            metadata,
            gross_amount,
            seller,
            royalty,
        )
    }

    /// Ham don gian: chi co platform fee + creator, khong royalty.
    ///
    /// - Dung cho nhung cho ban khong muon config Royalty phuc tap (vd FREE mint).
    ///
    /// Tra ve: (platform_fee, creator_amount)
    public fun distribute_simple(
        payer: &signer,
        asset_metadata_addr: address,
        gross_amount: u64,
        creator: address,
    ): (u64, u64) {
        let (platform_fee, creator_amount) = compute_platform_fee(gross_amount);
        let metadata: Object<Metadata> =
            object::address_to_object<Metadata>(asset_metadata_addr);
        let (_, fee_receiver) = Config::get_fee_info();

        // Platform fee
        transfer_from_payer(payer, metadata, fee_receiver, platform_fee);
        // Phan con lai cho creator
        transfer_from_payer(payer, metadata, creator, creator_amount);

        (platform_fee, creator_amount)
    }
}
