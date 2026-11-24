-- =====================================================================
-- AGUATERA - Archivo 03: catalogos universales
-- Datos de referencia que necesita cualquier prestadora. No incluye datos
-- de ninguna empresa (eso va en el archivo 04).
-- Ejecutar despues de los archivos 01 y 02.
-- =====================================================================

set sqlblanklines on
set define off
whenever sqlerror exit failure rollback

-- Tipos de prestadora que maneja el ERSSAN
insert into tipo_prestadora (codigo, nombre) values ('JS',    'Juntas de saneamiento');
insert into tipo_prestadora (codigo, nombre) values ('AP',    'Aguaterías privadas');
insert into tipo_prestadora (codigo, nombre) values ('OTROS', 'Otras prestadoras');
insert into tipo_prestadora (codigo, nombre) values ('ESSAP', 'Empresa de Servicios Sanitarios del Paraguay S.A.');
insert into tipo_prestadora (codigo, nombre) values ('CV',    'Comisión vecinal');

-- Regimenes de prestacion (Ley 1614/2000)
insert into regimen_prestacion
  (codigo, nombre, base_legal, instrumento_habilitante, revision_tarifaria_anios, horizonte_evaluacion_anios)
values ('CONCESIONARIO', 'Concesionario', 'Ley 1614/2000, art. 26', 'CONTRATO_CONCESION', 5, null);
insert into regimen_prestacion
  (codigo, nombre, base_legal, instrumento_habilitante, revision_tarifaria_anios, horizonte_evaluacion_anios)
values ('PERMISIONARIO', 'Permisionario', 'Ley 1614/2000, art. 28', 'ACTO_PERMISO', 3, 10);

-- Roles
insert into rol (nombre, descripcion) values
  ('USUARIO_FINAL', 'Abonado: consulta su consumo, comprobantes y pagos');
insert into rol (nombre, descripcion) values
  ('ADMINISTRADOR', 'Miembro administrativo de la prestadora');
insert into rol (nombre, descripcion) values
  ('ADMIN_PLATAFORMA', 'Area tecnica: gestiona prestadoras');

-- Permisos
insert into permiso (codigo, nombre, descripcion) values ('COMPROBANTE_VER_PROPIOS', 'Ver mis comprobantes',          'CU-003: el abonado consulta sus propios comprobantes');
insert into permiso (codigo, nombre, descripcion) values ('CONSUMO_VER_PROPIO',      'Ver mi consumo',               'CU-010: el abonado consulta su propio consumo');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_INICIAR',            'Pagar un comprobante',         'CU-013: el abonado inicia un pago por la pasarela');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_VER_PROPIOS',        'Ver mi historial de pagos',    'CU-016: el abonado consulta sus propios pagos');
insert into permiso (codigo, nombre, descripcion) values ('USUARIO_APROBAR',         'Autorizar y aprobar usuarios', 'CU-002: revisa documentos y aprueba o rechaza cuentas');
insert into permiso (codigo, nombre, descripcion) values ('USUARIO_GESTIONAR',       'Gestionar usuarios y roles',   'CU-005: crea, modifica, asigna rol y desactiva usuarios');
insert into permiso (codigo, nombre, descripcion) values ('PERSONA_GESTIONAR',       'Gestionar personas',           'CU-006: registra y mantiene personas');
insert into permiso (codigo, nombre, descripcion) values ('NODO_GESTIONAR',          'Gestionar nodos y medidores',  'CU-007: registra nodos, dispositivos y calibraciones');
insert into permiso (codigo, nombre, descripcion) values ('TARIFA_GESTIONAR',        'Gestionar tarifas',            'CU-008: carga y reemplaza tarifas');
insert into permiso (codigo, nombre, descripcion) values ('CONSUMO_VER_EMPRESA',     'Ver consumo de la prestadora', 'CU-010: consulta el consumo de cualquier usuario de su prestadora');
insert into permiso (codigo, nombre, descripcion) values ('CONSUMO_CORREGIR',        'Corregir consumo',             'CU-011: corrige una lectura con motivo y auditoria');
insert into permiso (codigo, nombre, descripcion) values ('COMPROBANTE_VER_EMPRESA', 'Ver comprobantes de la prestadora', 'CU-003: consulta los comprobantes de sus usuarios');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_EFECTIVO_REGISTRAR', 'Registrar pago en efectivo',   'CU-015: registra pagos de boca de cobranza o cobrador');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_VER_EMPRESA',        'Ver pagos de la prestadora',   'CU-016: consulta los pagos de sus usuarios');
insert into permiso (codigo, nombre, descripcion) values ('CORTE_ANULAR',            'Anular un corte pendiente',    'CU-019: anula un corte antes de su ejecucion, con motivo');
insert into permiso (codigo, nombre, descripcion) values ('REPORTE_GENERAR',         'Generar reportes',             'CU-023: reportes administrativos y del ERSSAN');
insert into permiso (codigo, nombre, descripcion) values ('AUDITORIA_VER',           'Consultar la auditoria',       'CU-024: consulta la bitacora, en solo lectura');
insert into permiso (codigo, nombre, descripcion) values ('ALERTA_GESTIONAR',        'Atender alertas de nodos',     'CU-025: consulta el tablero y registra la atencion');
insert into permiso (codigo, nombre, descripcion) values ('PARAMETRO_GESTIONAR',     'Gestionar parametros',         'Ampliacion: modifica los parametros de su prestadora');
insert into permiso (codigo, nombre, descripcion) values ('PLANTILLA_GESTIONAR',     'Gestionar plantillas',         'Ampliacion: edita los textos de las notificaciones');
insert into permiso (codigo, nombre, descripcion) values ('PRESTADORA_GESTIONAR',    'Gestionar prestadoras',        'CU-027: registra prestadoras y su administrador inicial');
insert into permiso (codigo, nombre, descripcion) values ('TASA_REFERENCIA_GESTIONAR', 'Cargar la tasa activa del BCP', 'Ampliacion: tope legal del interes moratorio (art. 62 y 95)');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_ANULAR',            'Anular un pago',               'Anula o revierte un pago registrado, con motivo');
insert into permiso (codigo, nombre, descripcion) values ('CONCILIACION_GESTIONAR',  'Resolver pagos por conciliar', 'Resuelve los pagos recibidos que no calzan con un comprobante');
insert into permiso (codigo, nombre, descripcion) values ('EGRESO_VER',              'Ver egresos',                  'Consulta los egresos pagados y por vencer y el balance de ingresos y egresos');
insert into permiso (codigo, nombre, descripcion) values ('EGRESO_GESTIONAR',        'Gestionar egresos',            'Registra, modifica y anula egresos y sus cuotas');
insert into permiso (codigo, nombre, descripcion) values ('EGRESO_PAGAR',            'Registrar el pago de cuotas de egresos', 'Registra el pago de cada cuota de un egreso');
insert into permiso (codigo, nombre, descripcion) values ('BENEFICIARIO_GESTIONAR',  'Gestionar beneficiarios',      'Registra a quienes la prestadora les paga');
insert into permiso (codigo, nombre, descripcion) values ('TASA_RETRIBUTIVA_GESTIONAR', 'Gestionar la tasa retributiva', 'Carga la tasa del ERSSAN por regimen, tipo de prestadora y tamano (art. 22 de la Ley 1614 y art. 30 del Decreto 18880)');
insert into permiso (codigo, nombre, descripcion) values ('NODO_MONITOREAR', 'Monitorear los nodos', 'Consulta el seguimiento de cada nodo: ultimo estado, senal, bateria, alertas y ordenes');
insert into permiso (codigo, nombre, descripcion) values ('SERVICIO_MANUAL_REGISTRAR', 'Registrar cortes y reconexiones manuales', 'Registra cortes y reconexiones sin nodo y envia ordenes manuales de cierre y apertura');
insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_GESTIONAR', 'Gestionar planes de pago', 'Crea, confirma y cierra planes de pago para usuarios morosos');
insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_VER', 'Ver planes de pago', 'Consulta los planes de pago de la prestadora y su cumplimiento');
insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_VER_PROPIO', 'Ver mi plan de pago', 'El usuario consulta su propio plan de pago y sus cuotas');

insert into permiso (codigo, nombre, descripcion) values ('INTIMACION_GESTIONAR', 'Gestionar intimaciones de pago', 'Emite y registra la notificacion de las intimaciones previas al corte');
insert into permiso (codigo, nombre, descripcion) values ('INTIMACION_VER_PROPIA', 'Ver mis intimaciones', 'El usuario consulta las intimaciones de pago que recibio');
insert into permiso (codigo, nombre, descripcion) values ('FERIADO_GESTIONAR', 'Gestionar el calendario de feriados', 'Carga los dias no laborables que se excluyen del computo de los plazos en dias habiles');

insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_CONFIGURAR', 'Configurar el pago online', 'Configura el proveedor de pago online de la prestadora, sus claves y su ambiente');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_VER', 'Ver pagos online', 'Consulta los pedidos de pago online y su traza');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_REALIZAR', 'Pagar online', 'El usuario inicia un pago online de sus comprobantes');
insert into permiso (codigo, nombre, descripcion) values ('PROVEEDOR_PAGO_GESTIONAR', 'Gestionar proveedores de pago', 'Administra el catalogo de proveedores de pago de la plataforma');

insert into permiso (codigo, nombre, descripcion) values ('AUDITORIA_PLATAFORMA_VER', 'Consultar la auditoria de todas las prestadoras', 'RF-34: la plataforma audita los registros de las prestadoras activas e inactivas');

-- Permisos de cada rol
insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('USUARIO_FINAL', 'COMPROBANTE_VER_PROPIOS'),
    ('USUARIO_FINAL', 'CONSUMO_VER_PROPIO'),
    ('USUARIO_FINAL', 'PAGO_INICIAR'),
    ('USUARIO_FINAL', 'PAGO_VER_PROPIOS'),
    ('ADMINISTRADOR', 'USUARIO_APROBAR'),
    ('ADMINISTRADOR', 'USUARIO_GESTIONAR'),
    ('ADMINISTRADOR', 'PERSONA_GESTIONAR'),
    ('ADMINISTRADOR', 'NODO_GESTIONAR'),
    ('ADMINISTRADOR', 'TARIFA_GESTIONAR'),
    ('ADMINISTRADOR', 'CONSUMO_VER_EMPRESA'),
    ('ADMINISTRADOR', 'CONSUMO_CORREGIR'),
    ('ADMINISTRADOR', 'COMPROBANTE_VER_EMPRESA'),
    ('ADMINISTRADOR', 'PAGO_EFECTIVO_REGISTRAR'),
    ('ADMINISTRADOR', 'PAGO_VER_EMPRESA'),
    ('ADMINISTRADOR', 'CORTE_ANULAR'),
    ('ADMINISTRADOR', 'REPORTE_GENERAR'),
    ('ADMINISTRADOR', 'AUDITORIA_VER'),
    ('ADMINISTRADOR', 'ALERTA_GESTIONAR'),
    ('ADMINISTRADOR', 'PARAMETRO_GESTIONAR'),
    ('ADMINISTRADOR', 'PLANTILLA_GESTIONAR'),
    ('ADMINISTRADOR', 'PAGO_ANULAR'),
    ('ADMINISTRADOR', 'CONCILIACION_GESTIONAR'),
    ('ADMINISTRADOR', 'EGRESO_VER'),
    ('ADMINISTRADOR', 'EGRESO_GESTIONAR'),
    ('ADMINISTRADOR', 'EGRESO_PAGAR'),
    ('ADMINISTRADOR', 'BENEFICIARIO_GESTIONAR'),
    ('ADMINISTRADOR', 'NODO_MONITOREAR'),
    ('ADMINISTRADOR', 'SERVICIO_MANUAL_REGISTRAR'),
    ('ADMIN_PLATAFORMA', 'PRESTADORA_GESTIONAR'),
    ('ADMIN_PLATAFORMA', 'TASA_RETRIBUTIVA_GESTIONAR'),
    ('ADMIN_PLATAFORMA', 'TASA_REFERENCIA_GESTIONAR'));

-- Permisos agregados desde el paso 11J (planes de pago, intimacion, pago online y auditoria)
insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'PLAN_PAGO_GESTIONAR'),
    ('ADMINISTRADOR', 'PLAN_PAGO_VER'),
    ('USUARIO_FINAL', 'PLAN_PAGO_VER_PROPIO'),
    ('ADMINISTRADOR', 'INTIMACION_GESTIONAR'),
    ('USUARIO_FINAL', 'INTIMACION_VER_PROPIA'),
    ('ADMIN_PLATAFORMA', 'FERIADO_GESTIONAR'),
    ('ADMINISTRADOR', 'PAGO_ONLINE_CONFIGURAR'),
    ('ADMINISTRADOR', 'PAGO_ONLINE_VER'),
    ('USUARIO_FINAL', 'PAGO_ONLINE_REALIZAR'),
    ('ADMIN_PLATAFORMA', 'PROVEEDOR_PAGO_GESTIONAR'),
    ('ADMIN_PLATAFORMA', 'AUDITORIA_PLATAFORMA_VER'));

-- Tipos de dispositivo
insert into tipo_dispositivo (codigo, nombre) values ('LORA',           'Placa LoRa (Heltec LoRa32 V3)');
insert into tipo_dispositivo (codigo, nombre) values ('CAUDALIMETRO',   'Caudalímetro');
insert into tipo_dispositivo (codigo, nombre) values ('ELECTROVALVULA', 'Electroválvula');
insert into tipo_dispositivo (codigo, nombre) values ('PASARELA',       'Pasarela local (Raspberry Pi 5)');
insert into tipo_dispositivo (codigo, nombre) values ('RECEPTOR_LORA',  'Receptor LoRa de la pasarela');

-- Tipos de alerta (CU-025)
insert into tipo_alerta (codigo, nombre, severidad) values ('SIN_COMUNICACION',     'Nodo sin comunicación',                 'CRITICA');
insert into tipo_alerta (codigo, nombre, severidad) values ('VALVULA_FALLA',        'La electroválvula no respondió',        'CRITICA');
insert into tipo_alerta (codigo, nombre, severidad) values ('REPLAY_DETECTADO',     'Paquete repetido (posible ataque)',     'CRITICA');
insert into tipo_alerta (codigo, nombre, severidad) values ('PAQUETE_INVALIDO',     'Paquete con firma o cifrado inválido',  'CRITICA');
insert into tipo_alerta (codigo, nombre, severidad) values ('CONSUMO_CERO_ANORMAL', 'Consumo cero anormal',                   'ADVERTENCIA');
insert into tipo_alerta (codigo, nombre, severidad) values ('SENSOR_DESCONECTADO',  'Caudalímetro desconectado',             'CRITICA');
insert into tipo_alerta (codigo, nombre, severidad) values ('SIN_CONFIRMACION',     'El nodo no confirmó una orden',         'CRITICA');

-- Tipos de notificacion (CU-022)
insert into tipo_notificacion (codigo, nombre) values ('COMPROBANTE_EMITIDO', 'Comprobante mensual emitido');
insert into tipo_notificacion (codigo, nombre) values ('PAGO_RECIBIDO',       'Pago recibido');
insert into tipo_notificacion (codigo, nombre) values ('DEUDA_ACUMULADA',     'Deuda acumulada en mora');
insert into tipo_notificacion (codigo, nombre) values ('AVISO_CORTE',         'Aviso previo de corte');
insert into tipo_notificacion (codigo, nombre) values ('CORTE',               'Servicio cortado');
insert into tipo_notificacion (codigo, nombre) values ('REACTIVACION',        'Servicio reactivado');
insert into tipo_notificacion (codigo, nombre) values ('CUENTA_APROBADA',     'Cuenta de usuario aprobada');
insert into tipo_notificacion (codigo, nombre) values ('CUENTA_RECHAZADA',    'Cuenta de usuario rechazada');

-- Planes de servicio (solo dos: Basico y Estandar; el dashboard es beneficio del Estandar)
insert into plan_servicio (codigo, nombre, descripcion, incluye_medicion, incluye_dashboards)
values ('BASICO', 'Basico', 'Usuarios, comprobantes, pagos, mora y notificaciones. El corte es manual.', 'N', 'N');
insert into plan_servicio (codigo, nombre, descripcion, incluye_medicion, incluye_dashboards)
values ('ESTANDAR', 'Estandar', 'Todo lo del plan Basico mas nodos, lecturas, alertas, corte automatico y dashboard basico.', 'S', 'S');

-- Tipos de cargo de la tarifa
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_FIJO',      'Cargo fijo mensual', 'GS_MES', 'S');
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CV_AGUA_POTABLE', 'Cargo variable de agua potable', 'GS_M3', 'S');
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_CONEXION',  'Cargo por conexion domiciliaria (pago unico)', 'GS_UNICO', 'N');
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_DESCONEXION', 'Cargo de desconexion por falta de pago', 'GS_UNICO', 'N');
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_RECONEXION', 'Cargo de reconexion del servicio', 'GS_UNICO', 'N');


-- Categorias de egreso
insert into categoria_egreso (codigo, nombre) values ('ENERGIA_ANDE',     'Energia electrica (ANDE)');
insert into categoria_egreso (codigo, nombre) values ('MANO_OBRA',        'Mano de obra (plomero, electricista)');
insert into categoria_egreso (codigo, nombre) values ('INSUMOS_OFICINA',  'Insumos de oficina');
insert into categoria_egreso (codigo, nombre) values ('INSUMOS_PLOMERIA', 'Insumos de plomeria (canos y accesorios)');
insert into categoria_egreso (codigo, nombre) values ('TASA_ERSSAN',      'Tasa retributiva (ERSSAN)');
insert into categoria_egreso (codigo, nombre) values ('OTROS',            'Otros egresos');

-- Parametros configurables por prestadora (los limites minimo y maximo son
-- provisorios, salvo GASTOS_COBRO_PCT cuyo tope viene de los reglamentos)
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('DIAS_VENCIMIENTO', 'Dias de plazo para pagar',
        'Dias desde el cierre del periodo hasta el vencimiento del comprobante. Minimo 10 dias: la factura debe recibirse con no menos de diez dias de anticipacion (Ley 1614, art. 35 g)', 'DIAS', 10, 10, 30);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('DIAS_MORA_CORTE', 'Dias de mora para el aviso previo de corte',
        'Mora a partir de la cual se envia el aviso previo (CU-017). Minimo 92 dias: la ley permite el corte con un retraso superior a tres meses (Ley 1614, art. 54)', 'DIAS', 92, 92, 365);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('DIAS_GRACIA_CORTE', 'Dias de gracia tras el aviso de corte',
        'Plazo de la intimacion previa al corte, contado desde su notificacion, en dias habiles. Minimo 15 dias (Ley 1614, art. 54; Reglamento de Calidad, art. 81)', 'DIAS', 15, 15, 60);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('INTERES_MORA_ANUAL_PCT', 'Interes moratorio anual',
        'Porcentaje anual sobre el saldo adeudado. Tope: tasa activa del BCP (art. 62 y 95). Cero = no cobra interes.',
        'PORCENTAJE', 0, 0, 100);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('GASTOS_COBRO_PCT', 'Gastos de gestion de cobro',
        'Porcentaje sobre la deuda en mora. Maximo 2 % (art. 62 y 95).',
        'PORCENTAJE', 0, 0, 2);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('TASA_ACTIVA_BCP_PCT', 'Tasa activa nominal promedio del BCP',
        'Dato de plataforma: tasa informada por el BCP que limita el interes de las prestadoras.',
        'PORCENTAJE', 0, 0, 100);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('EGRESO_CUOTAS_MAX', 'Cuotas maximas de un egreso',
        'Cantidad maxima de cuotas en que puede registrarse un egreso', 'CUOTAS', 24, 1, 60);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('PLAN_PAGO_ENTREGA_PCT', 'Entrega inicial del plan de pago',
        'Porcentaje de la deuda que el moroso entrega para financiar el resto. Lo define cada prestadora (limites provisorios).',
        'PORCENTAJE', 30, 0, 100);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('PLAN_PAGO_CUOTAS_MAX', 'Cuotas maximas del plan de pago',
        'Cantidad maxima de cuotas mensuales en que se financia el saldo de la deuda (limites provisorios).',
        'CUOTAS', 12, 1, 60);

-- Monitoreo de nodos y ordenes (Paso 13A)
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('MINUTOS_SIN_COMUNICACION', 'Minutos sin comunicacion del nodo',
        'Minutos sin recibir lecturas de un nodo activo para considerarlo sin comunicacion y generar la alerta.',
        'MINUTOS', 120, 15, 1440);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('HORAS_CONSUMO_CERO', 'Horas con consumo cero',
        'Horas seguidas sin consumo en un nodo que si comunica, para generar la alerta de consumo cero anormal.',
        'HORAS', 48, 1, 720);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('MINUTOS_CONFIRMACION_ORDEN', 'Minutos para confirmar una orden',
        'Minutos que una orden al nodo puede esperar sin confirmarse antes de darse por fallida o expirada.',
        'MINUTOS', 30, 5, 1440);

-- Proveedores de pago online (catalogo de la plataforma)
insert into proveedor_pago (codigo, nombre, version_api, observacion)
values ('BANCARD_VPOS', 'Bancard vPOS 2.0', '0.3 (guia tecnica Single Buy 1.25.1)',
        'Pasarela de pago de Bancard, red Infonet. Produccion por el 443; el ambiente de pruebas usa el puerto 8888 y requiere un relevo. Cada prestadora se afilia con su propio codigo de comercio y sus claves.');
insert into proveedor_pago (codigo, nombre, version_api, observacion)
values ('SIMULADOR', 'Simulador de pasarela de pago', '0.3',
        'Solo para desarrollo y pruebas. No se puede configurar en produccion.');

commit;

prompt 03_catalogos.sql terminado
