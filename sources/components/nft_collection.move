module vendor_nft::NftCollection {
    use std::string::String;
    use std::option;
    use std::signer;
    use aptos_framework::object::{Self, Object};
    use aptos_token_objects::collection;
    use aptos_token_objects::token;

    /// Resource lưu trữ quyền (Capability) để mint thêm NFT vào collection.
    /// Resource này sẽ được lưu tại object của Collection (không phải account user).
    struct CollectionCaps has key {
        mutator_ref: collection::MutatorRef,
    }

    /// Resource lưu trữ quyền mint NFT của một Collection cụ thể.
    /// Lưu ý: Với Token V2, quyền mint gắn liền với Object collection.
    /// Chúng ta cần lưu `MutatorRef` để có thể chỉnh sửa collection (vd Description),
    /// và quan trọng là dùng signer của creator để mint.
    /// Tuy nhiên, để contract tự động mint, ta cần cơ chế ủy quyền hoặc Resource Account.
    /// Trong phạm vi đơn giản này, ta sẽ giả định 'creator' vẫn là người ký transaction mint
    /// HOẶC ta lưu `ExtendRef` để contract tự ký.
    
    // Đơn giản hóa: Lưu quyền mint tại địa chỉ collection object
    struct MintCap has key {
        mint_ref: collection::MutatorRef, 
        // Token V2 không cần "MintRef" riêng, chỉ cần signer của creator.
        // Nhưng nếu muốn contract mint thay, ta cần extend_ref của object creator.
    }

    /// Tạo 1 Collection mới (Unlimted supply cho Edition).
    /// Trả về địa chỉ của Collection Object.
    public fun create_collection(
        creator: &signer,
        title: &String,
        description: &String,
        media_uri: &String,
    ): address {
        // Tạo collection unlimited supply
        let constructor_ref = collection::create_unlimited_collection(
            creator,
            *description,
            *title,
            option::none(), // royalty
            *media_uri,
        );

        let object_signer = object::generate_signer(&constructor_ref);
        let collection_addr = object::address_from_constructor_ref(&constructor_ref);

        // Lưu trữ MutatorRef nếu sau này muốn sửa đổi metadata collection
        let mutator_ref = collection::generate_mutator_ref(&constructor_ref);
        
        move_to(&object_signer, CollectionCaps {
            mutator_ref,
        });

        collection_addr
    }

    /// Mint 1 NFT thuộc collection (Token V2 Object).
    /// NFT này sẽ được chuyển ngay cho `recipient`.
    public fun mint_edition_nft(
        creator: &signer, // Cần signer của người tạo collection để mint
        collection_title: &String, // Token V2 mint cần tên collection
        name: &String, // Tên NFT (Vd: "My Art #1")
        description: &String,
        media_uri: &String,
        recipient: address,
    ): address {
        let token_constructor_ref = token::create(
            creator,
            *collection_title,
            *description,
            *name,
            option::none(), // royalty
            *media_uri,
        );

        let token_addr = object::address_from_constructor_ref(&token_constructor_ref);
        let token_obj = object::object_with_constructor_ref<token::Token>(&token_constructor_ref);

        // Chuyển quyền sở hữu object NFT cho recipient
        object::transfer(creator, token_obj, recipient);
        
        token_addr
    }
}
