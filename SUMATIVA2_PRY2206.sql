VARIABLE b_anio_proceso NUMBER;
EXEC :b_anio_proceso := 2026;

DECLARE

    v_anio_proceso NUMBER := :b_anio_proceso - 1;
    v_porc_aporte  NUMBER;
    v_aporte_sbif  NUMBER;

    v_total_reg    NUMBER := 0;
    v_contador     NUMBER := 0;

 
    e_sin_datos EXCEPTION;


    TYPE t_tipos IS VARRAY(2) OF VARCHAR2(50);
    v_tipos t_tipos := t_tipos(
        'AVANCE EN EFECTIVO',
        'SÚPER AVANCE EN EFECTIVO'
    );

    ------------------------------------------------------------------
    -- REGISTRO PL/SQL
    ------------------------------------------------------------------
    TYPE r_detalle IS RECORD (
        numrun            cliente.numrun%TYPE,
        dvrun             cliente.dvrun%TYPE,
        nro_tarjeta       tarjeta_cliente.nro_tarjeta%TYPE,
        nro_transaccion   transaccion_tarjeta_cliente.nro_transaccion%TYPE,
        fecha_transaccion transaccion_tarjeta_cliente.fecha_transaccion%TYPE,
        tipo_transaccion  tipo_transaccion_tarjeta.nombre_tptran_tarjeta%TYPE,
        monto_transaccion transaccion_tarjeta_cliente.monto_transaccion%TYPE
    );
    v_reg r_detalle;

    CURSOR c_detalle IS
        SELECT
            c.numrun,
            c.dvrun,
            tc.nro_tarjeta,
            t.nro_transaccion,
            t.fecha_transaccion,
            tt.nombre_tptran_tarjeta,
            t.monto_transaccion
        FROM cliente c
        JOIN tarjeta_cliente tc ON tc.numrun = c.numrun
        JOIN transaccion_tarjeta_cliente t ON t.nro_tarjeta = tc.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tt ON tt.cod_tptran_tarjeta = t.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anio_proceso
        ORDER BY t.fecha_transaccion, c.numrun;


    CURSOR c_resumen (p_mes NUMBER, p_tipo VARCHAR2) IS
        SELECT
            SUM(monto_transaccion) total_monto,
            SUM(aporte_sbif) total_aporte
        FROM detalle_aporte_sbif
        WHERE EXTRACT(MONTH FROM fecha_transaccion) = p_mes
          AND tipo_transaccion = p_tipo;

BEGIN

    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_aporte_sbif';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_aporte_sbif';


    SELECT COUNT(*)
    INTO v_total_reg
    FROM transaccion_tarjeta_cliente t
    JOIN tipo_transaccion_tarjeta tt
      ON tt.cod_tptran_tarjeta = t.cod_tptran_tarjeta
    WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anio_proceso
      AND (
            UPPER(tt.nombre_tptran_tarjeta) = v_tipos(1)
         OR UPPER(tt.nombre_tptran_tarjeta) = v_tipos(2)
      );

    IF v_total_reg = 0 THEN
        RAISE e_sin_datos;
    END IF;

   
    OPEN c_detalle;
    LOOP
        FETCH c_detalle INTO v_reg;
        EXIT WHEN c_detalle%NOTFOUND;

        -- Validar tipo contra VARRAY (PL/SQL, no SQL)
        IF UPPER(v_reg.tipo_transaccion) = v_tipos(1)
        OR UPPER(v_reg.tipo_transaccion) = v_tipos(2) THEN

            BEGIN
                SELECT porc_aporte_sbif
                INTO v_porc_aporte
                FROM tramo_aporte_sbif
                WHERE v_reg.monto_transaccion
                BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

                v_aporte_sbif := ROUND(v_reg.monto_transaccion * v_porc_aporte / 100);

                INSERT INTO detalle_aporte_sbif VALUES (
                    v_reg.numrun,
                    v_reg.dvrun,
                    v_reg.nro_tarjeta,
                    v_reg.nro_transaccion,
                    v_reg.fecha_transaccion,
                    v_reg.tipo_transaccion,
                    v_reg.monto_transaccion,
                    v_aporte_sbif
                );

                v_contador := v_contador + 1;

            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    DBMS_OUTPUT.PUT_LINE(
                        'No existe tramo SBIF para monto: ' || v_reg.monto_transaccion
                    );
            END;
        END IF;
    END LOOP;
    CLOSE c_detalle;

  
    FOR m IN 1..12 LOOP
        FOR i IN 1..v_tipos.COUNT LOOP
            DECLARE
                v_monto  NUMBER := 0;
                v_aporte NUMBER := 0;
            BEGIN
                OPEN c_resumen(m, v_tipos(i));
                FETCH c_resumen INTO v_monto, v_aporte;
                CLOSE c_resumen;

                IF v_monto IS NOT NULL THEN
                    INSERT INTO resumen_aporte_sbif VALUES (
                        TO_CHAR(v_anio_proceso) || LPAD(m,2,'0'),
                        v_tipos(i),
                        v_monto,
                        v_aporte
                    );
                END IF;
            END;
        END LOOP;
    END LOOP;

    ------------------------------------------------------------------
    -- CONFIRMACIÓN TRANSACCIONAL
    ------------------------------------------------------------------
    IF v_contador = v_total_reg THEN
        COMMIT;
    ELSE
        ROLLBACK;
    END IF;

EXCEPTION
    WHEN e_sin_datos THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('No existen avances o súper avances para el período.');

    WHEN OTHERS THEN
        ROLLBACK;
        DBMS_OUTPUT.PUT_LINE('Error inesperado: ' || SQLERRM);
END;
/


SELECT *
FROM detalle_aporte_sbif
ORDER BY fecha_transaccion, numrun;

SELECT *
FROM resumen_aporte_sbif
