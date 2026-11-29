# despues_de_instalar

Todo lo que se ejecuta **despues** de instalar el esquema (scripts 00 a 19). Ninguno forma parte de la instalacion.

## Puesta en marcha (solo en el esquema real)
| Archivo | Para que sirve |
|---|---|
| `18A_2_admin_inicial.sql` | Crea el primer administrador de la prestadora (pide la clave sin mostrarla) |
| `16B_1_aprobar_tarifa_historica.sql`, `16B_2_cargar_usuarios.sql`, `16B_3_cargar_historial.sql` | Carga de la tarifa y de los usuarios e historial reales de Pytyvora |
| `15A_medicion_emision.sql` | Medicion de tiempos de la emision |
| `13b_ords_rotar_cliente.sql` | Rota el secreto de un cliente REST (si se expuso) |

## Migraciones sobre una base ya instalada
| Archivo | Para que sirve |
|---|---|
| `M01_quitar_sms.sql` | Quita SMS como canal de notificacion (borra las 8 plantillas SMS y reemplaza los dos CHECK de canal). Probar primero en AGUATERA_PRUEBA y luego correr `13F_pruebas_notificacion`. Las instalaciones nuevas ya salen sin SMS |

## Datos de demostracion para probar la aplicacion (borrar al terminar)
`17B_demo_pago_online.sql`, `19B_1_usuario_final_prueba.sql` (crea `PRUEBA_FINAL`; desactivarlo antes de produccion),
`21B_1_solicitud_pendiente_prueba.sql` y `21B_3_limpiar_solicitud_prueba.sql`, `22B_3_limpiar_conexiones_prueba.sql`.

## Pruebas de los scripts 14 a 19 (cada una hace rollback)
| Archivo | Prueba |
|---|---|
| `P14a_seguridad`, `P14b_planes_pago`, `P14c_usuarios`, `P14d_conexion`, `P14e_anulacion` | Paquetes y vistas del script 14 |
| `P17a_vpos_token`, `P17b_vpos_mensajes`, `P17c_vpos_http` | Firmas, mensajes y transporte de Bancard |
| `P17d_adaptador_iniciar_consultar`, `P17e_adaptador_rollback`, `P17f_adaptador_confirmacion` | Adaptador de Bancard (por etapas) |
| `P17g_pago_online`, `P17h_proceso_diario` | Pedido de pago y proceso diario con Bancard simulado |
| `P18_secretos_acceso` | `DESCIFRAR` ya no se llama directamente |

Se ejecutan como AGUATERA, despues de los scripts 14 a 19. Las suites `13G` y `13I` de `pruebas_procesos/` (que corre el 11)
son de la version anterior de esos dos paquetes: el 11 va **antes** del 17; despues del 17 valen `P17g` y `P17h`.
