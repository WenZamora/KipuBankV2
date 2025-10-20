// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;
////  IMPORTS
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

////LIBRERIAS 
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

////INTERFACES
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

///@title KipuBankV2 
///@author Wendy Zamora
///@notice Permite a usuarios depositar y retirar ETH teniendo ciertas consideraciones
contract KipuBankV2 is Ownable, ReentrancyGuard  {
    ////DECLARACION DE TIPOS
    using SafeERC20 for IERC20;

    ////CONSTANTES
    ///@notice variable constante para almacenar el heartbeat del Data Feed
    uint16 constant ORACLE_HEARTBEAT = 3600; // Para usar en _getLatestPriceUSD
    ///@notice variable constante para almacenar el factor de decimales de ETH a USD 
    uint256 constant DECIMAL_FACTOR = 1 * 10 ** 20;

    //// VARIABLES
	///@notice variable inmutable para almacenar el umbral fijo que se puede retirar por transaccion
	uint256 public immutable i_maxRetiroUSD;
    /// @notice variable inmutable para almacenar el limite global de depositos
    uint256 public immutable i_bankCapUSD;
    /// @notice variable para ir almacenando el total depositado
    uint256 public s_totalDepositosUSD;
    ///@notice variable para llevar registro del nro de depositos 
    uint256 public s_contDepositos;
    ///@notice variable para llevar registro del nro de retiros
    uint256 public s_contRetiros;

    address public constant ETH_ADDRESS = address(0);  /////////////////!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1

    /// @notice Mapping para almacenar el valor depositado por usuario
    //mapping(address usuario => uint256 valor) public s_depositos;
    mapping(address => mapping(address => uint256 valor)) public s_depositos;
    /// @notice Mapping para rastrear la instancia del Chainlink Price Feed para cada token (address(0) para ETH)
    mapping(address => AggregatorV3Interface) public s_tokenOracles; 


    //// EVENTOS

	///@notice evento emitido cuando se realiza un deposito nuevo
    event KipuBank_DepositoRecibido(address usuario, address indexed token, uint256 valor);
    ///@notice evento emitido cuando se realiza un retiro
	event KipuBank_RetiroRealizado(address usuario, address indexed token, uint256 valor);
    ///@notice evento emitido cuando se registra o actualiza un nuevo Oracle de precio
    event KipuBank_OracleRegistrado(address indexed token, address oracle); //El indexed en la dirección del token para permitir búsquedas y filtrado rápido en el explorador de bloques.
	

    //// ERRORES

    ///@notice error emitido cuando el valor a tranferir hace que se supere el limite global
    error KipuBank_ExcedeLimiteGlobal(uint256 tatal, uint256 valor);
	///@notice error emitido cuando el valor a retirar supera el fondo disponible
    error KipuBank_FondoInsuficiente(uint256 fondo, uint256 valor);
    ///@notice error emitido cuando el monto a retirar es superiror al limite permitido por transaccion
    error KipuBank_SuperaLimiteXTransaccion(uint256 limite, uint256 valor);
	///@notice error emitido cuando falla la transferencia
	error KipuBank_TransferenciaFallida(address token, uint256 valor);
    //@notice error emitido cuando un valor de inicializacion es invalido
    error KipuBank_ValorInvalido(uint256);
    //@notice error emitido cuando el monto ETH no es valido
    error KipuBank_MontoETHInvalido();
    
    ///@notice error emitido cuando el token no tiene un oracle registrado (necesario para _getLatestPriceUSD)
    error KipuBank_OracleNoRegistrado(address token); 
    ///@notice error emitido cuando el precio retornado por el oraculo es invalido o cero
    error KipuBank_PrecioInvalido(); 
    ///@notice error emitido cuando la ultima actualizacion del oraculo es demasiado antigua
    error KipuBank_StalePrice();


    ////MODIFICADORES

    ///@notice modificador para validar que no se supera el limiite de transaccion
    modifier dentroLimite(uint256 _valor){
        if(_valor > i_maxRetiroUSD) revert KipuBank_SuperaLimiteXTransaccion(i_maxRetiroUSD, _valor);
        _;
    }


    //// FUNCIONES ////

    //// CONSTRUCTOR
    constructor(uint256 _maxRetiroUSD, uint256 _bankCapUSD) Ownable(msg.sender){// bankCap -> limite del banco
		//Checks 
        //si el valor (max retiro) es cero, revertir y le paso el valor del MaxRetiro al error 
        if (_maxRetiroUSD == 0) revert KipuBank_ValorInvalido(_maxRetiroUSD);
        //Si elvalor es cero, revierto y le paso el valor al error
        if (_bankCapUSD == 0) revert KipuBank_ValorInvalido(_bankCapUSD);  

        //Effects
        i_maxRetiroUSD = _maxRetiroUSD;
        i_bankCapUSD = _bankCapUSD;
	}

    ///@notice función para recibir los depositos
	///@dev esta función debe sumar el valor depositado por cada usuario a lo largo del tiempo
    ///@dev esta función debe sumar el valor depositado al valor total de depositos ya acumulados
    //@dev esta función debe contar la cantidad de deposutos realizados.
    ///@dev esta función debe emitir un evento informando el deposito.
    function depositar(address _token, uint256 _cantidad) public payable nonReentrant {        //verifico que el deposito no supere el limite global en el modifier
       //Checks
       //valido cant no sea cero
       if(_cantidad == 0) revert KipuBank_ValorInvalido(0);

        //valido si se deposita ETH-> msg.value tiene que conicidir con la _cantidad
        if (_token == ETH_ADDRESS){
            if (msg.value  != _cantidad) revert KipuBank_MontoETHInvalido();
        }
        else //verifico no enviar ETH adic
            if (msg.value > 0){ revert KipuBank_ValorInvalido(msg.value); 
        }

        //obtengo en USD
        uint256 valorDepositoUSD = _convertirTokenEnUSD(_token, _cantidad);

        //Limite global
        if (s_totalDepositosUSD + valorDepositoUSD > i_bankCapUSD) { revert KipuBank_ExcedeLimiteGlobal(s_totalDepositosUSD, valorDepositoUSD);}

        //Effects
        s_depositos[msg.sender][_token] += _cantidad;//actualizo el saldo del usuario
        s_totalDepositosUSD +=valorDepositoUSD; //actualizo el total global depositado
        s_contDepositos += 1; //actualizo el contador de depositos

        if (_token != ETH_ADDRESS) {
            IERC20(_token).safeTransferFrom(msg.sender, address(this), _cantidad);
        }

        //interact
        emit KipuBank_DepositoRecibido(msg.sender, _token, _cantidad);
    }

    //// RECEIVE & FALLBACK
    /// @notice Permite que el contrato reciba ETH enviado directamente sin calldata.
    /// @dev Redirige el ETH a la lógica de depositar para que se apliquen las validaciones (bankCap).
    receive() external payable{
        depositar(ETH_ADDRESS, msg.value);
    }

    /// @notice Función de reserva que se ejecuta cuando no se encuentra una función.
    /// @dev Si se envía ETH, lo procesa como un depósito (aunque la receive es la preferida).
    fallback() external payable {
        // Si envían ETH con datos desconocidos, también lo tratamos como un depósito
         depositar(ETH_ADDRESS, msg.value); 
    }

    ///@notice función para que el usuario retire fondos de su boveda
	///@param _cantidad El valor a retirar
    ///param _token Direccion del token a retirar
    ///@dev el valor a retirar debe estar dentro del limite, ademas debe haber fondo suficiente para poder retirar
    ///@dev esta funcion debe contar la cantidad de retiros realizados
    ///@dev esta función debe emitir un evento informando el retiro
    function retirar(address _token, uint256 _cantidad) external nonReentrant { //suficienteFondo(_valor) dentroLimite(_valor){         //validadciones en los modifier-- Agregue modificador nonReentrant
        //checks 
        //verifico que la cantidad no sea cero
        if(_cantidad == 0) revert KipuBank_ValorInvalido(0);
        //verifico que los fondos sean suficientes
        if (_cantidad > s_depositos[msg.sender][_token]) {  revert KipuBank_FondoInsuficiente(s_depositos[msg.sender][_token], _cantidad); }
        
        //limite de transaccion 
        uint256 valorRetiroUSD = _convertirTokenEnUSD(_token, _cantidad);

        // Usa la variable de límite en USD (i_maxRetiroUSD)
        if (valorRetiroUSD > i_maxRetiroUSD) { revert KipuBank_SuperaLimiteXTransaccion(i_maxRetiroUSD, valorRetiroUSD); }

        //effects 
        s_depositos[msg.sender][_token] -= _cantidad; //actualizo saldo del usuario (del token especifico)
        s_totalDepositosUSD -= valorRetiroUSD;//Actualizo el total global depositado
        s_contRetiros += 1; //actualizo el contador

        //interactions
        if(_token == ETH_ADDRESS){
            _transferirETH(_cantidad);
        }else{
            IERC20(_token).safeTransfer(msg.sender, _cantidad);
        }
         

        emit KipuBank_RetiroRealizado(msg.sender, _token, _cantidad);
	}

    /// @notice funcion privada tranfiere eth al usuario 
    ///@param _valor valor a tranferir
    ///@dev debe revertir si falla
    function _transferirETH(uint256 _valor) private {
        (bool exito, ) = msg.sender.call{value: _valor}("");
        if (!exito) revert KipuBank_TransferenciaFallida(msg.sender, _valor);
    }

    /// @notice Permite al admin registrar el Chainlink Oracle para un token o ETH (address(0)).
    /// @param _token La dirección del token (o address(0) para ETH).
    /// @param _oracle La dirección del Price Feed para ese token (ej. ETH/USD).
    function registrarOracle(address _token, address _oracle) external onlyOwner { //
       ///Check
        if (_oracle == address(0)) revert KipuBank_ValorInvalido(0); //El valor del oracle no puede ser cero

        //effect
        s_tokenOracles[_token] = AggregatorV3Interface(_oracle);
        
        //Event
        emit KipuBank_OracleRegistrado(_token, _oracle); 
    }

    /// @notice Recupera los datos más recientes del precio del Oracle para un token específico.
    /// @param _token La dirección del token (o address(0) para ETH).
    /// @return precio_ El precio en USD del token (con los decimales que devuelva el feed, típicamente 8).
    function _getUltPrecioUSD(address _token) private view returns (uint256 precio_) {  // Chainlink devuelve como int256
        AggregatorV3Interface priceFeed = s_tokenOracles[_token];

        // veo si esta registrado
        if (address(priceFeed) == address(0)) { revert KipuBank_OracleNoRegistrado(_token); }
        
        // Para obtener el precio y el tiempo de actualizacion
        (, int256 precio, , uint256 updatedAt, ) = priceFeed.latestRoundData(); 

        if (precio <= 0) revert KipuBank_PrecioInvalido(); //verifico precio valido
        if (block.timestamp - updatedAt > ORACLE_HEARTBEAT) revert KipuBank_StalePrice(); // precio no antiguo

        precio_ = uint256(precio);
    }

    // @notice función interna para realizar la conversión de la cantidad de token a su valor en USD.
    // @param _token La dirección del token (address(0) para ETH).
    // @param _cantToken La cantidad de token (en su decimal nativo) a ser convertida.
    // @return convertedAmountUSD_ El valor final en USD (con la estandarización aplicada por DECIMAL_FACTOR).
    function _convertirTokenEnUSD(address _token, uint256 _cantidadToken) internal view returns (uint256 cantidadConvertidaUSD_) {
        // Obtengo el precio en USD 
        uint256 precio = _getUltPrecioUSD(_token); 

        cantidadConvertidaUSD_ = (_cantidadToken * precio) / DECIMAL_FACTOR;
    }

    ///@notice funcion para ver el fondo disponible
    ///@param usuario usuario del que se quiere conocer los fondos disponibles
    ///@dev esta funcion debe devolver el fondo disponible del usuario
    function verFondo(address usuario, address _token) external view returns (uint256 valor){
        return s_depositos[usuario][_token];
    }

    ///@notice funcion para ver la cantidad de depositos 
    ///@dev esta funcion debe devolver la cantidad de depositos realizados
    function verContDepositos() external view returns (uint256 valor){
        return s_contDepositos;
    }

    ///@notice funcion para ver la cantidad de retiros 
    ///@dev esta funcion debe devolver la cantidad de retiros realizados
    function verContRetiros() external view returns (uint256 valor){
        return s_contRetiros;
    }

    /// @notice Recupera el precio en USD actual de un token registrado 
    /// @param _token La dirección del token 
    /// @return precioUSD El precio en USD del token 
    function verPrecioUSD(address _token) external view returns (uint256 precioUSD) {
        return _getUltPrecioUSD(_token); 
    }

    /// @notice Recupera el valor total de depósitos en el banco, medido en USD
    /// @return totalUSD El total de depósitos globales acumulados en USD
    function verTotalDepositosUSD() external view returns (uint256 totalUSD) {
        return s_totalDepositosUSD;
    }
    /// @notice Recupera el límite máximo que se puede retirar en una sola transacción, medido en USD
    /// @return limiteUSD El límite máximo de retiro por transacción en USD
    function verLimiteRetiroUSD() external view returns (uint256 limiteUSD) {
        return i_maxRetiroUSD;
    }
}
