// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

// ===================================
//  INTERFACES NECESARIAS
// ===================================

// Interfaz para el token de pago (ej. DAI, USDC)
interface IERC20 {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
}

// Interfaz mínima para el token NFT (ERC-721)
interface IERC721 {
    function safeTransferFrom(address from, address to, uint256 tokenId) external;
    function ownerOf(uint256 tokenId) external view returns (address);
}

contract NFTMarketplace {
    
    // ===================================
    //  ESTRUCTURAS Y VARIABLES DE ESTADO
    // ===================================

    // Estructura para almacenar los detalles de cada listado
    struct Listing {
        uint256 price;           // Precio de venta (en unidades del token de pago)
        address seller;          // Dirección del vendedor
        uint256 royaltyFee;      // Porcentaje de regalía para el creador (ej. 500 = 5%)
        address royaltyReceiver; // Dirección a la que se paga la regalía
        bool isListed;           // Indicador de si el NFT está activo en el mercado
    }

    // Mapeo: Dirección del contrato NFT => Token ID => Detalles del Listado
    mapping(address => mapping(uint256 => Listing)) public s_listings;
    
    // El token ERC-20 usado para todas las transacciones de pago
    address public immutable i_paymentTokenAddress;
    
    // ===================================
    //  EVENTOS
    // ===================================

    event NFTListed(
        address indexed nftContract,
        uint256 indexed tokenId,
        address indexed seller,
        uint256 price
    );
    
    event NFTSold(
        address indexed nftContract,
        uint256 indexed tokenId,
        address indexed buyer,
        uint256 price
    );

    // ===================================
    //  CONSTRUCTOR
    // ===================================

    // Inicializa el contrato con la dirección del token que se usará para pagar (ej. DAI)
    constructor(address _paymentTokenAddress) {
        i_paymentTokenAddress = _paymentTokenAddress;
    }

    // ===================================
    //  FUNCIONES CORE: LISTAR
    // ===================================

    /// @notice Permite al propietario listar su NFT para la venta.
    /// @param nftContract La dirección del contrato ERC-721.
    /// @param tokenId El ID del token NFT.
    /// @param price La cantidad del token de pago deseada.
    /// @param royaltyFee El porcentaje de regalía (ej. 500 para 5%).
    /// @param royaltyReceiver Dirección a la que se envía la regalía.
    function listNFT(
        address nftContract,
        uint256 tokenId,
        uint256 price,
        uint256 royaltyFee,
        address royaltyReceiver
    ) public {
        // 1. Validaciones
        require(price > 0, "Price must be greater than zero");
        require(royaltyFee <= 10000, "Royalty fee too high (max 100%)");
        
        // 2. Seguridad: El vendedor debe ser el dueño del NFT y debe haber aprobado el marketplace.
        // Asumimos que la aprobación se hace externamente:
        // ERC721(nftContract).approve(address(this), tokenId);
        require(IERC721(nftContract).ownerOf(tokenId) == msg.sender, "Caller is not the owner");

        // 3. Crear el listado
        Listing storage listing = s_listings[nftContract][tokenId];
        listing.price = price;
        listing.seller = msg.sender;
        listing.royaltyFee = royaltyFee;
        listing.royaltyReceiver = royaltyReceiver;
        listing.isListed = true;
        
        emit NFTListed(nftContract, tokenId, msg.sender, price);
    }
    
    // ===================================
    //  FUNCIONES CORE: COMPRAR
    // ===================================

    /// @notice Permite a un usuario comprar un NFT listado.
    function buyNFT(
        address nftContract,
        uint256 tokenId
    ) public {
        Listing storage listing = s_listings[nftContract][tokenId];
        
        // 1. Validaciones del listado
        require(listing.isListed, "NFT is not currently listed");
        require(msg.sender != listing.seller, "Cannot buy your own NFT");
        
        uint256 totalPrice = listing.price;
        uint256 royaltyFee = listing.royaltyFee;

        // 2. Transferir el token de pago del Comprador al contrato (requiere aprobación previa del ERC20)
        // El comprador debe haber aprobado previamente al marketplace para gastar el totalPrice de su token de pago.
        IERC20 paymentToken = IERC20(i_paymentTokenAddress);
        require(paymentToken.transferFrom(msg.sender, address(this), totalPrice), "Payment transfer failed");

        // 3. Calcular y distribuir regalías (ROYALTIES)
        uint256 royaltyAmount = (totalPrice * royaltyFee) / 10000; // 10000 = 100%
        uint256 sellerProceeds = totalPrice - royaltyAmount;

        // a. Pagar al creador/receptor de regalías
        if (royaltyAmount > 0) {
            // Nota: En un sistema real, esta transferencia debe ser manejada de forma segura (pull payment).
            require(paymentToken.transferFrom(address(this), listing.royaltyReceiver, royaltyAmount), "Royalty payment failed");
        }

        // b. Pagar al vendedor
        // Nota: Igual, esto podría ser un 'pull payment' para mayor seguridad.
        require(paymentToken.transferFrom(address(this), listing.seller, sellerProceeds), "Seller payment failed");
        
        // 4. Transferir el NFT al comprador
        IERC721(nftContract).safeTransferFrom(address(this), msg.sender, tokenId);

        // 5. Limpiar el listado
        listing.isListed = false;

        emit NFTSold(nftContract, tokenId, msg.sender, totalPrice);
    }
    
    // ===================================
    //  FUNCIONES UTILIDAD
    // ===================================

    /// @notice Permite al vendedor remover su listado (si no se ha vendido).
    function cancelListing(address nftContract, uint256 tokenId) public {
        Listing storage listing = s_listings[nftContract][tokenId];
        
        require(listing.isListed, "NFT is not listed");
        require(listing.seller == msg.sender, "Only seller can cancel listing");
        
        // Transferir el NFT de vuelta al vendedor
        IERC721(nftContract).safeTransferFrom(address(this), msg.sender, tokenId);

        // Limpiar el listado
        listing.isListed = false;
        
        // La memoria del listado se mantiene, pero 'isListed' es false.
    }
}