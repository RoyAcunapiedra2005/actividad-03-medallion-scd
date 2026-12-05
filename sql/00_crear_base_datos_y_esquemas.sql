/* =====================================================================
   Actividad 03 - Carga de datos y SCD con arquitectura Medallion
   Script 00: Crear base de datos y esquemas
   ---------------------------------------------------------------------
   Capas:
     bronze -> datos crudos tal como llegan en el CSV (texto)
     stage  -> capa Silver: datos limpios, tipados y rechazos
     gold   -> dimensiones con reglas SCD0, SCD1, SCD2, SCD3, SCD4, SCD6
     etl    -> control: lotes, bitacora y alertas
   ADVERTENCIA: si la base ya existe, se elimina y se vuelve a crear.
   ===================================================================== */
USE master;
GO

IF DB_ID(N'Actividad03_MedallionSCD') IS NOT NULL
BEGIN
    ALTER DATABASE Actividad03_MedallionSCD SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Actividad03_MedallionSCD;
END;
GO

CREATE DATABASE Actividad03_MedallionSCD;
GO

USE Actividad03_MedallionSCD;
GO

CREATE SCHEMA etl;     -- Control de ejecuciones y lotes
GO
CREATE SCHEMA bronze;  -- Capa Bronze (cruda)
GO
CREATE SCHEMA stage;   -- Capa Silver (limpieza y calidad)
GO
CREATE SCHEMA gold;    -- Capa Gold (dimensiones SCD)
GO

SELECT name AS Esquema
FROM sys.schemas
WHERE name IN (N'etl', N'bronze', N'stage', N'gold')
ORDER BY name;
GO
