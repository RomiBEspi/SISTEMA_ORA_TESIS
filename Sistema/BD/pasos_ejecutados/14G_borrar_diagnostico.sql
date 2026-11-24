-- =====================================================================
-- AGUATERA - Paso 14G: borra el servicio temporal de diagnostico (14F)
-- Ejecutar como AGUATERA.
-- =====================================================================
set define off
begin
  begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/diagnostico/*'); exception when others then null; end;
  begin ords.delete_module(p_module_name => 'diagnostico'); exception when others then null; end;
  commit;
end;
/
select count(*) as modulos_de_diagnostico from user_ords_modules where name = 'diagnostico';
