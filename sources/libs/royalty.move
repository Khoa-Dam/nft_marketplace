module vendor_nft::Royalty {
    use std::vector;
    use cedra_framework::fungible_asset::Metadata;
    use cedra_framework::object::{Self, Object};
    use cedra_framework::primary_fungible_store;
    use cedra_token_objects::royalty as cedra_royalty;

    /// 10_000 = 100%
    const MAX_BPS: u64 = 10_000;

    const E_INVALID_SHARES: u64 = 1;

    struct RoyaltyRecipient has copy, drop, store {
        addr: address,
        share_bps: u64,
    }

    ///  PHAI cho type Royalty public de module khac dung
    public struct Royalty has copy, drop, store {
        recipients: vector<RoyaltyRecipient>,
        total_bps: u64,
    }

    /// Tao Royalty tu 2 vector (addr + shares)
    public fun new_royalty(
        addrs: vector<address>,
        shares_bps: vector<u64>,
    ): Royalty {
        let n = vector::length(&addrs);
        // Allow empty check
        assert!(n == vector::length(&shares_bps), E_INVALID_SHARES);

        if (n == 0) {
            return Royalty {
                recipients: vector::empty<RoyaltyRecipient>(),
                total_bps: 0,
            }
        };

        let i = 0;
        let total = 0;
        let recs = vector::empty<RoyaltyRecipient>();

        while (i < n) {
            let addr_ref = vector::borrow(&addrs, i);
            let share_ref = vector::borrow(&shares_bps, i);
            let share = *share_ref;
            assert!(share > 0, E_INVALID_SHARES);

            vector::push_back(
                &mut recs,
                RoyaltyRecipient {
                    addr: *addr_ref,
                    share_bps: share,
                }
            );

            total = total + share;
            i = i + 1;
        };

        assert!(total <= MAX_BPS, E_INVALID_SHARES);

        Royalty {
            recipients: recs,
            total_bps: total,
        }
    }

    /// Getter cho total_bps de module khac doc
    public fun total_bps(r: &Royalty): u64 {
        r.total_bps
    }

    public fun compute_royalty_amount(
        gross_amount: u64,
        royalty: &Royalty,
    ): (u64, u64) {
        if (gross_amount == 0 || royalty.total_bps == 0) {
            return (0, gross_amount)
        };
        let royalty_amount = gross_amount * royalty.total_bps / MAX_BPS;
        let seller_amount = gross_amount - royalty_amount;
        (royalty_amount, seller_amount)
    }

    public fun distribute_royalty(
        payer: &signer,
        asset_metadata: Object<Metadata>,
        royalty_amount: u64,
        royalty: &Royalty,
    ) {
        if (royalty_amount == 0 || royalty.total_bps == 0) {
            return
        };

        let n = vector::length(&royalty.recipients);
        let i = 0;
        let remaining = royalty_amount;

        while (i < n) {
            let r_ref = vector::borrow(&royalty.recipients, i);

            let part =
                if (i == n - 1) {
                    remaining
                } else {
                    royalty_amount * r_ref.share_bps / royalty.total_bps
                };

            if (part > 0) {
                primary_fungible_store::transfer(
                    payer,
                    asset_metadata,
                    r_ref.addr,
                    part,
                );
            };

            remaining = remaining - part;
            i = i + 1;
        };
    }

    /// Lay Royalty tu Token Object
    public fun get_royalty(token_addr: address): Royalty {
        let token_obj = object::address_to_object<Metadata>(token_addr);
        let royalty_opt = cedra_royalty::get(token_obj);

        if (std::option::is_some(&royalty_opt)) {
            let r = std::option::extract(&mut royalty_opt);
            let num = cedra_royalty::numerator(&r);
            let den = cedra_royalty::denominator(&r);
            let payee = cedra_royalty::payee_address(&r);

            if (den == 0) {
                 return Royalty {
                    recipients: vector::empty<RoyaltyRecipient>(),
                    total_bps: 0,
                }
            };

            // Map (num/den) -> bps (parts per 10000)
            let bps = (num * 10000) / den;

            let recipients = vector::empty<RoyaltyRecipient>();
            vector::push_back(&mut recipients, RoyaltyRecipient {
                addr: payee,
                share_bps: bps,
            });

            Royalty {
                recipients,
                total_bps: bps,
            }
        } else {
             Royalty {
                recipients: vector::empty<RoyaltyRecipient>(),
                total_bps: 0,
            }
        }
    }
}
