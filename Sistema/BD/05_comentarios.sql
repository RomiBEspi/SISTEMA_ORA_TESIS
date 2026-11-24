-- =====================================================================
-- AGUATERA - Archivo 05: comentarios de tablas
-- Quedan en el diccionario de Oracle (USER_TAB_COMMENTS) y sirven de base
-- para el diccionario de datos de la tesis (4.1.1).
-- Este archivo se puede ejecutar tambien sobre la base que ya esta en uso:
-- no cambia ninguna estructura.
-- =====================================================================

set sqlblanklines on
set define off

comment on table tipo_prestadora       is 'Catalogo de tipos de prestadora que maneja el ERSSAN (JS, AP, OTROS, ESSAP, CV).';
comment on table regimen_prestacion    is 'Catalogo de regimenes de prestacion: permisionario o concesionario (Ley 1614/2000).';
comment on table empresa               is 'Prestadora del servicio. Todo dato de negocio se aisla por ID_EMPRESA. La fila con ES_SISTEMA = S representa a la plataforma.';
comment on table persona               is 'Persona registrada en una prestadora (tabla centralizada). La cedula es opcional (se completa despues) y, cuando existe, es unica por empresa.';
comment on table rol                   is 'Roles de acceso: USUARIO_FINAL, ADMINISTRADOR y ADMIN_PLATAFORMA.';
comment on table permiso               is 'Catalogo de permisos del sistema, derivados de los casos de uso.';
comment on table rol_permiso           is 'Permisos que tiene cada rol.';
comment on table usuario               is 'Cuenta de acceso de una persona. El usuario proceso_sistema representa a los procesos automaticos y no puede iniciar sesion.';
comment on table usuario_rol           is 'Roles asignados a cada usuario.';
comment on table tipo_documento        is 'Documentos que cada prestadora exige a un usuario nuevo.';
comment on table documento_usuario     is 'Documentos presentados por un usuario, con su estado de revision. El archivo se guarda en la base.';
comment on table plan_servicio         is 'Planes de servicio de la plataforma (Basico y Estandar) definidos por banderas de funciones.';
comment on table suscripcion           is 'Historial de planes de cada prestadora. Solo una suscripcion activa por empresa.';
comment on table auditoria_aplicativo  is 'Bitacora de acciones de la aplicacion. Es de solo insercion.';
comment on table auditoria_db          is 'Bitacora de eventos a nivel de base de datos. Es de solo insercion.';
comment on table tipo_dispositivo      is 'Catalogo de piezas fisicas: placa LoRa, caudalimetro, electrovalvula, pasarela y receptor LoRa.';
comment on table dispositivo           is 'Inventario de piezas fisicas. La identidad y la clave LoRa pertenecen a la placa, no al nodo.';
comment on table pasarela              is 'Punto logico de una zona: la pasarela local que comunica los nodos con la nube.';
comment on table pasarela_dispositivo  is 'Historial de las piezas (Raspberry y receptor LoRa) que implementan una pasarela.';
comment on table conexion              is 'Cuenta de servicio de una persona en un domicilio. Lleva el estado del servicio: activo, en mora o cortado.';
comment on table nodo                  is 'Punto de medicion de una conexion: placa LoRa, caudalimetro y electrovalvula. Una conexion tiene como maximo un nodo activo.';
comment on table nodo_dispositivo      is 'Historial de las piezas que componen cada nodo, con fecha y motivo de cada cambio.';
comment on table calibracion           is 'Calibracion de un caudalimetro contra un volumen patron. El factor se calcula solo. Una vigente por caudalimetro.';
comment on table lectura               is 'Lectura enviada por un nodo: litros acumulados y contador de mensaje (anti-repeticion). El valor original no se modifica.';
comment on table tipo_alerta           is 'Catalogo de alertas de nodos (CU-025).';
comment on table alerta_nodo           is 'Alertas detectadas en los nodos y su atencion. Una sola alerta no resuelta por nodo y tipo.';
comment on table tipo_cargo            is 'Catalogo de cargos de una tarifa: fijo mensual, variable por metro cubico y cargo unico de conexion.';
comment on table tarifa                is 'Cabecera de la tarifa de una prestadora. Nace pendiente de aprobacion del ERSSAN. Una vigente por empresa.';
comment on table tarifa_cargo          is 'Cargos de una tarifa, una fila por cargo. No se modifican una vez aprobada la tarifa.';
comment on table comprobante           is 'Comprobante emitido a una conexion: mensual o de cargo de conexion. Un mensual no anulado por conexion y periodo.';
comment on table detalle_comprobante   is 'Conceptos de cada comprobante (cargo fijo, consumo, mora, etc.).';
comment on table pago                  is 'Transaccion de pago de una conexion (efectivo o pasarela). Se aplica a uno o varios comprobantes; lo no aplicado queda como saldo a favor. La referencia externa es unica por empresa.';
comment on table pago_conciliacion     is 'Pagos recibidos que no se pueden asociar a una conexion o comprobante y quedan para conciliar manualmente.';
comment on table pago_aplicacion       is 'Aplicacion de un pago confirmado a un comprobante. Origen directo o saldo a favor. No se borra: se revierte con motivo.';
comment on table evento_servicio       is 'Hechos del ciclo de mora de una conexion: mora, aviso previo, corte y reactivacion. Registra el nodo y el medio de los cortes.';
comment on table parametro             is 'Catalogo de parametros configurables por prestadora, con valor por defecto y limites.';
comment on table parametro_empresa     is 'Valor elegido por cada prestadora para un parametro. Cada cambio queda en la auditoria.';
comment on table tipo_notificacion     is 'Catalogo de motivos de notificacion (CU-022).';
comment on table plantilla_notificacion is 'Texto de cada notificacion por prestadora, tipo y canal (correo, SMS, WhatsApp).';
comment on table notificacion          is 'Orden de notificar a una persona por un hecho. Se envia por los tres canales a la vez.';
comment on table notificacion_envio    is 'Envio de una notificacion por un canal. Es la evidencia de que se aviso al abonado.';
comment on table categoria_egreso      is 'Catalogo de categorias de egreso (energia electrica de la ANDE, mano de obra, insumos, tasa del ERSSAN, otros).';
comment on table beneficiario          is 'Persona o entidad a quien la prestadora le paga: ANDE, un plomero, una ferreteria.';
comment on table egreso                is 'Gasto de la prestadora: nace en borrador y se confirma cuando sus cuotas suman el total. Se anula con motivo, no se borra. La conexion es opcional.';
comment on table egreso_cuota          is 'Cuota de un egreso con su vencimiento y su pago. Las cuotas pendientes son los egresos por vencer.';
comment on table detalle_egreso        is 'Items de una compra (por ejemplo canos o insumos de oficina). Opcional: la suma debe igualar el total del egreso.';
comment on table tasa_retributiva      is 'Tasa retributiva del ERSSAN por regimen, tipo de prestadora y tramo de conexiones activas. Tope legal 2 %. Solo la carga la plataforma; no se modifica, se reemplaza con otra vigencia.';
comment on table orden_nodo            is 'Orden de cierre o apertura enviada a un nodo. Contador anti-repeticion asignado por la base; una sola orden abierta por nodo; se confirma con el estado de la valvula.';
comment on table plan_pago              is 'Plan de pago de una conexion en mora: entrega inicial y saldo en cuotas mensuales iguales. Un solo plan activo por conexion; el interes no supera el permitido a la prestadora.';
comment on table plan_pago_comprobante  is 'Comprobantes, y el saldo de cada uno, incluidos en un plan de pago. El saldo incluido no supera lo que el comprobante debe.';
comment on table plan_pago_cuota        is 'Cuota de un plan de pago (la numero 0 es la entrega). Guarda solo la parte financiada: la cuota total es esta mas el comprobante del mes.';
comment on table feriado                is 'Dias no laborables que se excluyen del conteo de dias habiles (lunes a viernes). Lo carga solo la plataforma; los movibles provisorios se marcan como no confirmados.';
comment on table intimacion             is 'Intimacion previa al corte por telegrama colacionado o nota. Guarda la deuda, los recargos y los costos intimados, el plazo en dias habiles y las fechas de notificacion y recepcion. Sin intimacion notificada y vencida no se corta.';
comment on table proveedor_pago         is 'Catalogo de proveedores de pago online que carga la plataforma (Bancard y un simulador para pruebas).';
comment on table config_pago_empresa    is 'Proveedor de pago online que elige cada prestadora, con su ambiente y sus claves (la privada, cifrada). Una sola configuracion principal por prestadora; el simulador no se usa en produccion.';
comment on table pedido_pago            is 'Cada intento de pago online de una conexion y su estado. Un solo pedido abierto por conexion; solo se aprueba con un pago confirmado por el mismo monto, sin comisiones para el usuario.';
comment on table evento_pago            is 'Traza de todo lo que se envia y recibe del proveedor de pago online. Es de solo insercion.';

prompt 05_comentarios.sql terminado

comment on column conexion.direccion is 'Direccion en texto para comprobantes y avisos. Se arma con la calle, la manzana y el lote.';
comment on column conexion.calle     is 'Calle del domicilio de la conexion (para agrupar reportes de mora por calle).';
comment on column conexion.nro_casa  is 'Numero de casa dentro de la calle. No es unico.';
comment on column conexion.manzana   is 'Manzana del domicilio.';
comment on column conexion.lote      is 'Lote del domicilio (puede llevar letra, por ejemplo 6-B).';
comment on column persona.cedula     is 'Cedula de identidad. Opcional: puede completarse despues de la carga inicial.';

comment on column config_pago_empresa.url_confirmacion is 'URL publica que Bancard invoca (single_buy_confirm). Es la misma que se carga en el perfil de la aplicacion del portal de comercios.';
comment on column config_pago_empresa.url_retorno      is 'return_url de single_buy: adonde vuelve el usuario al terminar el pago (tambien si la tarjeta es rechazada). Obligatoria para Bancard.';
comment on column config_pago_empresa.url_cancelacion  is 'cancel_url de single_buy: adonde vuelve el usuario si cancela. Opcional: Bancard usa la de retorno.';
comment on column pedido_pago.id_pedido                is 'Numero interno del pedido. Es el shop_process_id que se envia a Bancard (entero de hasta 15 digitos, unico).';
comment on column pedido_pago.id_externo               is 'Identificador del proceso que devuelve el proveedor (process_id de Bancard, hasta 20 caracteres).';
comment on column pedido_pago.descripcion              is 'Descripcion del pago. Bancard muestra solo los primeros 20 caracteres.';
comment on column pedido_pago.codigo_respuesta         is 'Codigo de respuesta del proveedor (response_code de Bancard: 2 caracteres, 00 = aprobada). No se muestra al usuario.';
comment on column pedido_pago.codigo_autorizacion      is 'Codigo de autorizacion (authorization_number). No se muestra al usuario.';
comment on column pedido_pago.tipo_medio               is 'Tipo de medio de pago informado por el proveedor (credit, debit, account_debit).';
comment on column pedido_pago.origen_tarjeta           is 'L = tarjeta local, I = internacional (card_source de Bancard). Dato de seguridad: no se muestra al usuario.';
comment on column pedido_pago.indice_riesgo            is 'Indice de riesgo de 0 a 9 (risk_index de Bancard; 0 = no disponible). Dato de seguridad: no se muestra al usuario.';
comment on column pedido_pago.tipo_reversa             is 'Como se revirtio un pedido aprobado: ROLLBACK (automatico del mismo dia), ANULACION (pedido manual a Bancard) o CONTRACARGO.';
comment on column pedido_pago.datos_adicionales        is 'JSON con el resto de lo que informa el proveedor (respuesta extendida, marca de la tarjeta, factura electronica). Nunca guarda datos de la tarjeta.';

