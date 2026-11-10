# Integración con Bancard vPOS 2.0: proceso, requisitos y cómo conectarlo a Oracle

Estado: investigación del 8 de noviembre de 2026. Marca lo verificado y lo que no se pudo verificar.

## 1. Fuentes

| Fuente | Tipo | Qué aporta |
|---|---|---|
| Guía "Integración con eCommerce Bancard, Compra Simple, versión 0.3.1" (copia en afd.gov.py) | Oficial de Bancard, versión antigua | Operaciones, tokens, campos, reglas del comercio |
| github.com/Bancard/bancard-checkout-js | Oficial de Bancard | Biblioteca del formulario de pago embebido y la precondición de acceso |
| comercios.bancard.com.py (portal de comercios) | Oficial de Bancard | Claves, ambiente de pruebas, trazas, lista de pruebas y documentación vigente; **requiere cuenta** |
| docs.oracle.com (Autonomous Database: APEX web services y notas de PL/SQL) | Oficial de Oracle | Restricciones de las llamadas salientes |
| wiki.adamspay.com y campa.dev | Terceros | Certificación y comportamiento del ambiente de pruebas |

No pude leer la guía vigente (la versión 1.9 o posterior está dentro del portal y la dirección pública devuelve error). La guía 0.3.1 es antigua: sirve para entender el flujo, pero hay que confirmar los campos con la versión vigente del portal.

## 2. Cómo es el proceso

1. **Alta:** el comercio debe estar registrado y habilitado por Bancard, con acceso al portal de comercios y al servicio vPOS (precondición que declara Bancard en su GitHub). No encontré una fuente oficial que diga que cualquiera pueda abrir un ambiente de pruebas por su cuenta ni que sea gratuito.
2. **Portal de comercios:** da acceso al ambiente de pruebas (staging) y producción, a la clave pública y la privada (se pueden regenerar), al perfil (nombre, logo y URL de confirmación), a la traza de interacciones y a una lista de pruebas.
3. **Ambientes:** pruebas `https://vpos.infonet.com.py:8888`; producción `https://vpos.infonet.com.py`.
4. **Certificación:** según un tercero, un comercio nuevo solo ve el ambiente de pruebas hasta que Bancard certifica la integración con un pago de prueba y habilita producción.
5. **Pruebas obligatorias** (lista del portal): un `single_buy` exitoso, un rollback manual de una transacción aprobada, una confirmación recibida correctamente y una consulta de confirmación.

## 3. Operaciones

| Operación | Quién la inicia | Detalle |
|---|---|---|
| `single_buy` | El sistema → Bancard | `POST /vpos/api/0.3/single_buy`. Devuelve un `process_id`. Con él se muestra el formulario de pago (iframe con `bancard-checkout.js`) o se redirige a `/payment/single_buy?process_id=...` |
| Confirmación | Bancard → el sistema | `POST` a la URL pública del comercio al terminar el pago. **Es la única prueba de que el usuario pagó.** Se debe responder HTTP 200 con `{"status":"success"}` en menos de 60 segundos |
| `single_buy/confirmations` | El sistema → Bancard | Consulta si un pedido se confirmó. Se usa si no llega la confirmación en 10 minutos |
| `single_buy/rollback` | El sistema → Bancard | Cancela un pedido abandonado o revierte un pago. Falla con `TransactionAlreadyConfirmed` si ya fue cuponado: entonces se pide la reversión a Bancard |

**Token** (md5, números con dos decimales y punto):
- `single_buy`: md5(clave_privada + shop_process_id + monto + moneda)
- confirmación: md5(clave_privada + shop_process_id + "confirm" + monto + moneda)
- consulta: md5(clave_privada + shop_process_id + "get_confirmation")
- rollback: md5(clave_privada + shop_process_id + "rollback" + "0.00")

`shop_process_id` es un entero definido por el comercio. El monto va en guaraníes. Respuestas: `response_code` 00 aprobada, 05 tarjeta inhabilitada, 12 transacción inválida, 15 tarjeta inválida, 51 fondos insuficientes.

## 4. Reglas que debe cumplir el comercio

- Bancard prueba la URL de confirmación **cada 5 minutos con un JSON vacío**: debe responder 200 sin fallar.
- La página de resultado muestra fecha y hora, número de pedido, importe, descripción de la respuesta y código de autorización. **No** muestra el código de respuesta, la respuesta extendida ni la información de seguridad.
- Debe tener una sección de **Contacto**.
- No se guardan datos de tarjeta.
- Reglamento de Calidad (art. 78 inc. 4 de permisionarios y art. 106 de concesionarios): **no se puede cobrar al usuario recargos ni comisiones por pagar con medios electrónicos.**

## 5. Cómo se conecta con Oracle

| Pieza | Herramienta | Nota |
|---|---|---|
| Llamar a Bancard | `APEX_WEB_SERVICE.MAKE_REST_REQUEST` | Con un host con nombre (no IP) |
| Recibir la confirmación | Servicio REST de ORDS (`POST`), público | Valida el token, es idempotente y siempre responde 200 con JSON |
| Calcular el token | `DBMS_CRYPTO.HASH` con MD5 | La clave privada debe estar disponible en el código |
| Mostrar el pago | Página de APEX con `bancard-checkout.js` | Hay que permitir el iframe de Bancard en la política de contenido de la aplicación |

### Dos limitaciones verificadas

1. **Puerto 8888.** En Autonomous Database con endpoint público, las llamadas salientes de APEX y UTL_HTTP solo permiten HTTPS por el **puerto 443**, y no se permiten direcciones IP (documentación de Oracle). El ambiente de pruebas de Bancard usa el puerto 8888. Opciones: (a) un relevo en el puerto 443 (por ejemplo NGINX en una máquina virtual gratuita de OCI con nombre y certificado) que reenvíe a `:8888`; (b) un simulador propio de Bancard dentro de la base para desarrollar. Producción usa el puerto 443 y no necesita relevo.
2. **Clave privada.** El token exige la clave privada en claro dentro del código. Las credenciales web de APEX no se pueden leer desde PL/SQL, así que la decisión anterior de guardar las claves ahí no alcanza para Bancard. Alternativas: clave cifrada en la base con la clave maestra en un esquema aparte; un secreto en OCI Vault; o que un relevo firme las peticiones.

## 6. Lo que hay que averiguar con Bancard

- Si hay un ambiente de pruebas para desarrolladores sin contrato, y su costo.
- Comisión por transacción en producción y plazo de acreditación.
- Tarjetas de prueba disponibles.
- Si el ambiente de pruebas ofrece un puerto 443.
- Requisitos y plazo de la certificación.
