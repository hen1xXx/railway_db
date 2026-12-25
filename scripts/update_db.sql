SET client_encoding TO 'UTF8';

CREATE OR REPLACE PROCEDURE issue_ticket(
    p_trip_id INT,
    p_seat_id INT,
    p_full_name VARCHAR,
    p_doc_num VARCHAR,
    p_birth_date DATE,
    p_dep_station_id INT,
    p_arr_station_id INT,
    p_price NUMERIC,
    p_cashier_id INT DEFAULT NULL,
    p_user_id INT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_passenger_id INT;
BEGIN
    SELECT id INTO v_passenger_id
    FROM passengers
    WHERE doc_series_number = p_doc_num;

    IF v_passenger_id IS NULL THEN
        INSERT INTO passengers (full_name, doc_series_number, birth_date)
        VALUES (p_full_name, p_doc_num, p_birth_date)
        RETURNING id INTO v_passenger_id;
    END IF;

    INSERT INTO tickets (
        trip_id, seat_id, passenger_id,
        departure_station_id, arrival_station_id,
        price, status, cashier_id, user_id
    )
    VALUES (
        p_trip_id, p_seat_id, v_passenger_id,
        p_dep_station_id, p_arr_station_id,
        p_price, 'Оплачен', p_cashier_id, p_user_id
    );
END;
$$;