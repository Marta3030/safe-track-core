# Roadmap Safety360 HSEQ

## Acceso de cuentas activas a evidencias propias
- [ ] Añadir y ejecutar 24 pruebas específicas de consulta, subida y eliminación para los cuatro roles activos; integrar en CI sin modificar políticas y confirmar que no persistan datos de prueba.

## Aislamiento de evidencias entre empresas
- [x] Añadir 16 pruebas de Storage entre cuentas activas de dos empresas, con controles positivos y confirmación de evidencias intactas; integrar en CI y ejecutar todas las comprobaciones sin modificar políticas. Pasaron las 117 comprobaciones y el control estructural en PostgreSQL 16 aislado; control negativo detectado en ambas direcciones y cero datos de prueba persistidos.

## Seguridad de cuentas desactivadas
- [x] Añadir y verificar 8 pruebas específicas de evidencias en Storage: consulta, subida y eliminación, controles de cuenta activa y revocación con la misma sesión; integrar en CI sin cambiar políticas. Suite completa: 101 comprobaciones y control estructural aprobados en PostgreSQL 16 aislado; control negativo detectado y sin datos de prueba persistidos.
- [x] Exigir cuenta activa en autorización y añadir una barrera RLS restrictiva sin alterar permisos existentes.
- [x] Ampliar pruebas de cuentas desactivadas y ejecutar todas las comprobaciones RLS en una base aislada (28 multiempresa, 15 autorización y 50 cuentas desactivadas).

- [x] Fase 1 · Arquitectura, diseño y navegación
- [x] Fase 2 · Modelo de datos en Cloud (tablas, RLS, índices)
- [x] Fase 3 · Módulo Accidentes e Incidentes
  - [x] Listado con búsqueda y filtros
  - [x] Crear / editar caso + guardar borrador
  - [x] Expediente del caso con estados
  - [x] Responsive y pruebas end-to-end

- [x] Fase 4 · Pestaña Investigación (entrevistas, secuencia, condiciones, controles)
- [ ] Fase 4b · Análisis causal (pendiente)
- [x] Fase 5 · Planes de acción
- [x] Fase 6 · MIPER, capacitaciones, reportes

## Próximas fases (prompts 6–12)
- [ ] 6 Análisis causal (inmediatas, básicas, organizacionales, raíz, 5 Porqués, historial)
- [x] 7 Plan de acción (estados, vencimientos, filtros, dashboard)
- [x] 8 Verificación de eficacia
- [x] 9 MIPER configurable 5x5 con historial
- [x] 10 Capacitaciones
- [x] 11 Cierre del caso
- [ ] 12 Dashboard definitivo
- [x] Fases 2 y 11 · Administración: estructura, invitaciones y roles, auditoría, notificaciones
