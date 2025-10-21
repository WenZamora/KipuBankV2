# KipuBankV2

## Descripción
**KipuBankV2** es una versión mejorada del contrato original `KipuBank`.
Su principal objetivo es aproximarse a un entorno de producción mediante la implementación de **soporte multi-token**, **contabilidad estable basada en USD** (a través de oráculos de Chainlink), y mejoras significativas en seguridad y trazabilidad. **Se han utilizado las librerías de OpenZeppelin (como `Ownable`, `ReentrancyGuard` y `SafeERC20`) para garantizar el control de acceso y la seguridad de las transacciones.**

---

## Mejoras Implementadas

1. **Control de Acceso con `Ownable` (OpenZeppelin)**
  - **`Ownable`:** Restringe funciones administrativas como `registrarOracle` al propietario del contrato.  
  - **Inmutabilidad:** Uso de variables immutable (`i_maxRetiroUSD`, `i_bankCapUSD`) para los límites, lo que ahorra gas y garantiza que los parámetros críticos no puedan ser alterados después del despliegue.
    
2. **Soporte Multi-Token y Contabilidad Anidada (ERC-20 & ETH)**
    - **Contabilidad:** El saldo de cada usuario se gestiona mediante un **mapping anidado** (`s_depositos`), permitiendo registrar la cantidad de *cualquier* token por separado.
    - **Identificación:** Se utiliza `address(0)` (`ETH_ADDRESS`) para representar y gestionar las transacciones con Ether (token nativo).
    - **Funciones:** Las funciones `depositar` y `retirar` fueron actualizadas para manejar la lógica de transferencia de ERC-20 (`safeTransferFrom`, `safeTransfer`) y ETH.

3. **Contabilidad Estable y Gestión de Riesgos basada en USD**
    - **Oráculos Chainlink:** Se integra `AggregatorV3Interface` para obtener el precio en USD de cualquier token registrado.
    - **Límites en USD:** Se establecen límites críticos (`i_maxRetiroUSD` y `i_bankCapUSD`) que se validan en tiempo real usando el valor en USD del token, protegiendo al banco de la volatilidad.
    - **Conversión de Decimales:** Se utiliza una lógica (`_convertirTokenEnUSD`) para manejar la diferencia de decimales entre los tokens y los price feeds, asegurando una conversión de valor precisa.

4. **Seguridad y Eficiencia (CEI, SafeERC20, Errores)**  
    - **Seguridad en Transferencias:** Uso de la declaración `using SafeERC20 for IERC20;` y de sus funciones `safeTransfer*` para transferencias ERC-20, previniendo fallos y *edge cases*.
    - **Patrón CEI y Reentrancy:** Aplicación estricta del patrón Checks-Effects-Interactions y uso del modificador `nonReentrant` en todas las funciones críticas.
    - **Observabilidad:** Reemplazo de `require` genéricos por Errores Personalizados de Solidity (`error KipuBank_...`), reduciendo el consumo de gas.

---

## Instrucciones de Despliegue

1. Abrir Remix IDE (https://remix.ethereum.org/) (o el entorno de desarrollo de su preferencia).
2. Crear un archivo `KipuBank.sol` dentro de la carpeta `contracts/` en la pestaña `File explorer` y copiar el código del contrato.
3. En la pestaña `Solidity compiler`, seleccionar la **versión del compilador** `0.8.30` y compilar el contrato.
4. Ir a la pestaña **Deploy & Run Transactions** y configurar:
   - **Environment:** Injected Web3 (para usar MetaMask u otra billetera)
   - **Account:** la cuenta de la testnet Sepolia (u otra testnet configurada en MetaMask).
   - **Contract:** Asegurarse de que esté seleccionado este contrato `KipuBank` 
    - **Constructor Arguments:** establecer los valores de los parámetros del constructor, por ejemplo:
     ```
     _minDeposit = 1000
     _maxDeposit = 100000
     ```
5. Hacer clic en **Deploy** y confirmar la transacción en MetaMask..

Una vez confirmada la transaccion, el contrato quedará desplegado en la testnet.

---

## Interacción con el Contrato

Una vez desplegado el contrato, se puede interactuar desde la pestaña `Deploy & run transactions` en Remix.

** Registro de Oráculos (Owner) ** 
- Debe ingresar la dirección del token y del oraculo.
- Hacer clic en **registrarOracle**
- El `owner` debe registrar el *Chainlink Price Feed* para cada token.

**Depositar fondos**
- Debe ingresar la direccion del contarto del token y el monto a retirar
  Valores de ejemplo: 0x0000000000000000000000000000000000000000, 1000000000000000000
- Hacer clic en **depositar**.
- Si es ERC-20:** Requiere **`approve()`** previo del usuario.
- Si es ETH:** Debe enviar el monto como `msg.value` y usar `0x000...` como dirección del token.


**Retirar fondos**
- Debe ingresar la direccion del contarto del token y el monto a retirar
   Valores de ejemplo: 0x0000000000000000000000000000000000000000, 200000000000000000000
- Hacer clic en **retirar**.
- El contrato validará que el saldo del token y el límite en USD no sean superados antes de ejecutar la transferencia.

** verTotalDepositosUSD **
- Hacer clic en **verTotalDepositosUSD**.
- Muestra el total de activos del banco, valorado en USD.

** verFondo **
- Debe ingresar la direccion del usuario y del token.
- Hacer clic en **verFondo**
- Muestra el saldo de un token específico para un usuario.

- 

---

## Decisiones de Diseño 
* **Trade-off: Modificadores vs. CEI:** Se decidió **eliminar los modificadores** de la primera versión ya que eran incompatibles con el mapeo anidado (`s_depositos`). Esto sacrificó una ligera reusabilidad por una **lógica más segura y explícita** dentro del patrón CEI de las funciones.
* **Gestión de Datos Stale:** La validación de la marca de tiempo (`block.timestamp - updatedAt > ORACLE_HEARTBEAT`) en `_getUltPrecioUSD` asegura que no se actúe sobre **precios obsoletos o inseguros**, mejorando la integridad de la contabilidad en USD.
* **Unificación ETH/ERC20:** El uso de `address(0)` (`ETH_ADDRESS`) simplificó enormemente el código al permitir que las transacciones con Ether y con tokens usen los mismos flujos de control (`if (_token == ETH_ADDRESS) {...} else {...}`).
