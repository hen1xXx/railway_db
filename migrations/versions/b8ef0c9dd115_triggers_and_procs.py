"""triggers_and_procs

Revision ID: b8ef0c9dd115
Revises: a1264c4467cd
Create Date: 2026-11-25 21:19:29.029009

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'b8ef0c9dd115'
down_revision: Union[str, Sequence[str], None] = 'a1264c4467cd'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # 1. Триггер: автоматическая генерация сетки мест при добавлении нового рейса
    op.execute("""
        CREATE OR REPLACE FUNCTION generate_trip_seats() RETURNS TRIGGER AS $$
        DECLARE
            carr RECORD;
            i INT;
        BEGIN
            FOR carr IN SELECT id, seats_count FROM carriages WHERE train_id = NEW.train_id LOOP
                FOR i IN 1..carr.seats_count LOOP
                    INSERT INTO trip_seats (trip_id, carriage_id, seat_number, is_occupied)
                    VALUES (NEW.id, carr.id, i, FALSE);
                END LOOP;
            END LOOP;
            RETURN NEW;
        END;
        $$ LANGUAGE plpgsql;

        CREATE TRIGGER trg_after_trip_insert
        AFTER INSERT ON trips
        FOR EACH ROW EXECUTE FUNCTION generate_trip_seats();
    """)

    # 2. Триггер: защита от двойного бронирования и автоосвобождение места при возврате
    op.execute("""
        CREATE OR REPLACE FUNCTION sync_seat_occupancy() RETURNS TRIGGER AS $$
        BEGIN
            IF (TG_OP = 'INSERT') THEN
                IF EXISTS (SELECT 1 FROM trip_seats WHERE id = NEW.seat_id AND is_occupied = TRUE) THEN
                    RAISE EXCEPTION 'Посадочное место уже занято! Двойное бронирование невозможно.';
                END IF;
                UPDATE trip_seats SET is_occupied = TRUE WHERE id = NEW.seat_id;
            ELSIF (TG_OP = 'UPDATE') THEN
                IF NEW.status = 'Возвращен' AND OLD.status <> 'Возвращен' THEN
                    UPDATE trip_seats SET is_occupied = FALSE WHERE id = NEW.seat_id;
                END IF;
            END IF;
            RETURN NEW;
        END;
        $$ LANGUAGE plpgsql;

        CREATE TRIGGER trg_ticket_seat_sync
        BEFORE INSERT OR UPDATE ON tickets
        FOR EACH ROW EXECUTE FUNCTION sync_seat_occupancy();
    """)

    # 3. Хранимая процедура: транзакционное оформление билета
    op.execute("""
        CREATE OR REPLACE PROCEDURE issue_ticket(
            p_trip_id INT,
            p_seat_id INT,
            p_full_name VARCHAR,
            p_doc VARCHAR,
            p_birth DATE,
            p_dep_station INT,
            p_arr_station INT,
            p_price NUMERIC,
            p_cashier_id INT
        )
        LANGUAGE plpgsql AS $$
        DECLARE
            v_passenger_id INT;
        BEGIN
            SELECT id INTO v_passenger_id FROM passengers WHERE doc_series_number = p_doc;
            IF v_passenger_id IS NULL THEN
                INSERT INTO passengers (full_name, doc_series_number, birth_date)
                VALUES (p_full_name, p_doc, p_birth)
                RETURNING id INTO v_passenger_id;
            END IF;

            INSERT INTO tickets (trip_id, seat_id, passenger_id, departure_station_id, arrival_station_id, price, status, cashier_id)
            VALUES (p_trip_id, p_seat_id, v_passenger_id, p_dep_station, p_arr_station, p_price, 'Оплачен', p_cashier_id);
        END;
        $$;
    """)


def downgrade() -> None:
    op.execute("DROP PROCEDURE IF EXISTS issue_ticket;")
    op.execute("DROP TRIGGER IF EXISTS trg_ticket_seat_sync ON tickets;")
    op.execute("DROP FUNCTION IF EXISTS sync_seat_occupancy;")
    op.execute("DROP TRIGGER IF EXISTS trg_after_trip_insert ON trips;")
    op.execute("DROP FUNCTION IF EXISTS generate_trip_seats;")
