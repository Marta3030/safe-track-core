# Pruebas automatizadas de RLS entre empresas

Objetivo: comprobar que las políticas corregidas en los 12 hallazgos (casos, investigaciones, causas, entrevistas y planes de acción) impiden que un usuario de una empresa lea o modifique datos de otra. No se modifica ninguna política existente.

## Qué se prueba

Para cada tabla afectada (`cases`, `investigations`, `investigation_causes`, `investigation_interviews`, `action_plans`):

1. Lectura entre empresas: el usuario de la Empresa B no ve filas de la Empresa A (resultado vacío).
2. Inserción entre empresas: B no puede crear filas que apunten a datos de A (rechazo por RLS).
3. Actualización entre empresas: B intenta editar filas de A; se confirma que no cambia nada.
4. Eliminación entre empresas: B intenta borrar filas de A; la fila sigue existiendo.
5. Control positivo: el usuario de A sí ve y edita sus propias filas (evita que la prueba pase porque todo esté bloqueado).

## Cómo se ejecuta

- Pruebas SQL dentro de una transacción que siempre termina en ROLLBACK: no deja datos ni cuentas en la base.
- Dentro de la transacción se crean dos empresas temporales, dos perfiles con rol prevencionista y datos mínimos en cada tabla.
- Se simula cada usuario cambiando a rol `authenticated` y fijando `request.jwt.claims` con su id, igual que lo haría la app.
- Cada comprobación lanza un error con mensaje claro si falla; al final imprime un resumen.

## Technical details

- Archivo: `supabase/tests/rls_cross_org.sql` (un único script con BEGIN … ROLLBACK).
- Runner: `scripts/test-rls.sh` que ejecuta el script con psql contra la base de Lovable Cloud y devuelve código ≠ 0 si alguna aserción falla.
- Las filas temporales de `auth.users`/`profiles` se crean solo dentro de la transacción revertida; si la creación de usuarios en `auth` no está permitida, se usan perfiles existentes de otra organización de prueba creada en la misma transacción mediante ids sintéticos solo en `public.profiles` y `user_roles` (sin tocar `auth`), o se informa al usuario.
- Añadir regla a AGENTS.md: las pruebas RLS corren en transacción con ROLLBACK y no alteran políticas.
- Ejecutar el script y reportar resultados por tabla y operación.
