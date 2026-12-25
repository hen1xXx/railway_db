--
-- PostgreSQL database dump
--

\restrict 6FCgE5XFbw5SisMXJ7gVN4hlW2Cgw3qbrx5lwP3Dq72KqNhfKZ4obCVF0KJLKRr

-- Dumped from database version 19.0
-- Dumped by pg_dump version 19.0

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

ALTER TABLE IF EXISTS ONLY public.trips DROP CONSTRAINT IF EXISTS trips_train_id_fkey;
ALTER TABLE IF EXISTS ONLY public.trips DROP CONSTRAINT IF EXISTS trips_route_id_fkey;
ALTER TABLE IF EXISTS ONLY public.trip_seats DROP CONSTRAINT IF EXISTS trip_seats_trip_id_fkey;
ALTER TABLE IF EXISTS ONLY public.trip_seats DROP CONSTRAINT IF EXISTS trip_seats_carriage_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_user_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_trip_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_seat_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_passenger_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_departure_station_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_cashier_id_fkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_arrival_station_id_fkey;
ALTER TABLE IF EXISTS ONLY public.route_stops DROP CONSTRAINT IF EXISTS route_stops_station_id_fkey;
ALTER TABLE IF EXISTS ONLY public.route_stops DROP CONSTRAINT IF EXISTS route_stops_route_id_fkey;
ALTER TABLE IF EXISTS ONLY public.carriages DROP CONSTRAINT IF EXISTS carriages_train_id_fkey;
DROP TRIGGER IF EXISTS trg_ticket_seat_sync ON public.tickets;
DROP TRIGGER IF EXISTS trg_after_trip_insert ON public.trips;
DROP INDEX IF EXISTS public.uq_tickets_active_trip_seat;
ALTER TABLE IF EXISTS ONLY public.users DROP CONSTRAINT IF EXISTS users_pkey;
ALTER TABLE IF EXISTS ONLY public.users DROP CONSTRAINT IF EXISTS users_login_key;
ALTER TABLE IF EXISTS ONLY public.trip_seats DROP CONSTRAINT IF EXISTS uq_trip_carriage_seat;
ALTER TABLE IF EXISTS ONLY public.carriages DROP CONSTRAINT IF EXISTS uq_train_carriage_num;
ALTER TABLE IF EXISTS ONLY public.route_stops DROP CONSTRAINT IF EXISTS uq_route_stop_order;
ALTER TABLE IF EXISTS ONLY public.route_stops DROP CONSTRAINT IF EXISTS uq_route_station;
ALTER TABLE IF EXISTS ONLY public.trips DROP CONSTRAINT IF EXISTS trips_pkey;
ALTER TABLE IF EXISTS ONLY public.trip_seats DROP CONSTRAINT IF EXISTS trip_seats_pkey;
ALTER TABLE IF EXISTS ONLY public.trains DROP CONSTRAINT IF EXISTS trains_train_number_key;
ALTER TABLE IF EXISTS ONLY public.trains DROP CONSTRAINT IF EXISTS trains_pkey;
ALTER TABLE IF EXISTS ONLY public.tickets DROP CONSTRAINT IF EXISTS tickets_pkey;
ALTER TABLE IF EXISTS ONLY public.stations DROP CONSTRAINT IF EXISTS stations_pkey;
ALTER TABLE IF EXISTS ONLY public.stations DROP CONSTRAINT IF EXISTS stations_esr_code_key;
ALTER TABLE IF EXISTS ONLY public.routes DROP CONSTRAINT IF EXISTS routes_route_code_key;
ALTER TABLE IF EXISTS ONLY public.routes DROP CONSTRAINT IF EXISTS routes_pkey;
ALTER TABLE IF EXISTS ONLY public.route_stops DROP CONSTRAINT IF EXISTS route_stops_pkey;
ALTER TABLE IF EXISTS ONLY public.passengers DROP CONSTRAINT IF EXISTS passengers_pkey;
ALTER TABLE IF EXISTS ONLY public.passengers DROP CONSTRAINT IF EXISTS passengers_doc_series_number_key;
ALTER TABLE IF EXISTS ONLY public.carriages DROP CONSTRAINT IF EXISTS carriages_pkey;
ALTER TABLE IF EXISTS ONLY public.alembic_version DROP CONSTRAINT IF EXISTS alembic_version_pkc;
ALTER TABLE IF EXISTS public.users ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.trips ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.trip_seats ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.trains ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.tickets ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.stations ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.routes ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.route_stops ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.passengers ALTER COLUMN id DROP DEFAULT;
ALTER TABLE IF EXISTS public.carriages ALTER COLUMN id DROP DEFAULT;
DROP SEQUENCE IF EXISTS public.users_id_seq;
DROP TABLE IF EXISTS public.users;
DROP SEQUENCE IF EXISTS public.trips_id_seq;
DROP TABLE IF EXISTS public.trips;
DROP SEQUENCE IF EXISTS public.trip_seats_id_seq;
DROP TABLE IF EXISTS public.trip_seats;
DROP SEQUENCE IF EXISTS public.trains_id_seq;
DROP TABLE IF EXISTS public.trains;
DROP SEQUENCE IF EXISTS public.tickets_id_seq;
DROP TABLE IF EXISTS public.tickets;
DROP SEQUENCE IF EXISTS public.stations_id_seq;
DROP TABLE IF EXISTS public.stations;
DROP SEQUENCE IF EXISTS public.routes_id_seq;
DROP TABLE IF EXISTS public.routes;
DROP SEQUENCE IF EXISTS public.route_stops_id_seq;
DROP TABLE IF EXISTS public.route_stops;
DROP SEQUENCE IF EXISTS public.passengers_id_seq;
DROP TABLE IF EXISTS public.passengers;
DROP SEQUENCE IF EXISTS public.carriages_id_seq;
DROP TABLE IF EXISTS public.carriages;
DROP TABLE IF EXISTS public.alembic_version;
DROP FUNCTION IF EXISTS public.sync_seat_occupancy();
DROP PROCEDURE IF EXISTS public.issue_ticket(IN p_trip_id integer, IN p_seat_id integer, IN p_full_name character varying, IN p_doc_num character varying, IN p_birth_date date, IN p_dep_station_id integer, IN p_arr_station_id integer, IN p_price numeric, IN p_cashier_id integer, IN p_user_id integer);
DROP FUNCTION IF EXISTS public.generate_trip_seats();
--
-- Name: generate_trip_seats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.generate_trip_seats() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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
        $$;


--
-- Name: issue_ticket(integer, integer, character varying, character varying, date, integer, integer, numeric, integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.issue_ticket(IN p_trip_id integer, IN p_seat_id integer, IN p_full_name character varying, IN p_doc_num character varying, IN p_birth_date date, IN p_dep_station_id integer, IN p_arr_station_id integer, IN p_price numeric, IN p_cashier_id integer DEFAULT NULL::integer, IN p_user_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public', 'pg_temp'
    AS $$
DECLARE
    v_passenger_id INT;
    v_seat_occupied BOOLEAN;
    v_trip_status   TEXT;
BEGIN
    -- 1. Блокируем строку места до конца транзакции (защита от гонки)
    SELECT is_occupied
      INTO v_seat_occupied
      FROM public.trip_seats
     WHERE id = p_seat_id
       AND trip_id = p_trip_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Место % для рейса % не найдено', p_seat_id, p_trip_id;
    END IF;

    IF COALESCE(v_seat_occupied, FALSE) THEN
        RAISE EXCEPTION 'Место % на рейсе % уже занято', p_seat_id, p_trip_id;
    END IF;

    -- 2. Проверяем рейс (блокируем строку при необходимости)
    SELECT status::text
      INTO v_trip_status
      FROM public.trips
     WHERE id = p_trip_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Рейс % не найден', p_trip_id;
    END IF;

    IF v_trip_status IN ('cancelled', 'completed') THEN
        RAISE EXCEPTION 'Продажа билетов по рейсу % закрыта (статус: %)', p_trip_id, v_trip_status;
    END IF;

    -- 3. Находим или создаём пассажира
    SELECT id
      INTO v_passenger_id
      FROM public.passengers
     WHERE doc_series_number = p_doc_num;

    IF v_passenger_id IS NULL THEN
        INSERT INTO public.passengers (full_name, doc_series_number, birth_date)
        VALUES (p_full_name, p_doc_num, p_birth_date)
        RETURNING id INTO v_passenger_id;
    END IF;

    -- 4. Оформляем билет
    INSERT INTO public.tickets (
        trip_id, seat_id, passenger_id,
        departure_station_id, arrival_station_id,
        price, status, cashier_id, user_id
    )
    VALUES (
        p_trip_id, p_seat_id, v_passenger_id,
        p_dep_station_id, p_arr_station_id,
        p_price, 'Оплачен', p_cashier_id, p_user_id
    );

    -- 5. Помечаем место занятым
    UPDATE public.trip_seats
       SET is_occupied = TRUE
     WHERE id = p_seat_id
       AND trip_id = p_trip_id;
END;
$$;


--
-- Name: sync_seat_occupancy(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sync_seat_occupancy() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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
        $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: alembic_version; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.alembic_version (
    version_num character varying(32) NOT NULL
);


--
-- Name: carriages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.carriages (
    id integer NOT NULL,
    train_id integer NOT NULL,
    carriage_number integer NOT NULL,
    carriage_type character varying(20) NOT NULL,
    service_class character varying(10) NOT NULL,
    seats_count integer NOT NULL,
    price_coeff numeric(4,2) NOT NULL,
    CONSTRAINT ck_carriage_num_positive CHECK ((carriage_number > 0)),
    CONSTRAINT ck_carriage_type CHECK (((carriage_type)::text = ANY (ARRAY[('Плацкарт'::character varying)::text, ('Купе'::character varying)::text, ('СВ'::character varying)::text, ('Сидячий'::character varying)::text]))),
    CONSTRAINT ck_seats_count_positive CHECK ((seats_count > 0))
);


--
-- Name: carriages_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.carriages_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: carriages_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.carriages_id_seq OWNED BY public.carriages.id;


--
-- Name: passengers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.passengers (
    id integer NOT NULL,
    full_name character varying(150) NOT NULL,
    doc_series_number character varying(30) NOT NULL,
    birth_date date NOT NULL,
    phone character varying(20),
    email character varying(100)
);


--
-- Name: passengers_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.passengers_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: passengers_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.passengers_id_seq OWNED BY public.passengers.id;


--
-- Name: route_stops; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.route_stops (
    id integer NOT NULL,
    route_id integer NOT NULL,
    station_id integer NOT NULL,
    stop_order integer NOT NULL,
    distance_km integer NOT NULL,
    stop_duration_min integer NOT NULL,
    CONSTRAINT ck_distance_non_negative CHECK ((distance_km >= 0)),
    CONSTRAINT ck_stop_order_positive CHECK ((stop_order > 0))
);


--
-- Name: route_stops_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.route_stops_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: route_stops_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.route_stops_id_seq OWNED BY public.route_stops.id;


--
-- Name: routes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.routes (
    id integer NOT NULL,
    route_code character varying(20) NOT NULL,
    name character varying(150) NOT NULL,
    base_tariff_per_km numeric(10,2) NOT NULL,
    CONSTRAINT ck_route_tariff_positive CHECK ((base_tariff_per_km > (0)::numeric))
);


--
-- Name: routes_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.routes_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: routes_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.routes_id_seq OWNED BY public.routes.id;


--
-- Name: stations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.stations (
    id integer NOT NULL,
    esr_code character varying(6) NOT NULL,
    name character varying(100) NOT NULL,
    city character varying(100) NOT NULL,
    region character varying(100) NOT NULL,
    CONSTRAINT chk_stations_esr_code_digits CHECK (((esr_code)::text ~ '^[0-9]{6}$'::text))
);


--
-- Name: stations_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.stations_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: stations_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.stations_id_seq OWNED BY public.stations.id;


--
-- Name: tickets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tickets (
    id integer NOT NULL,
    trip_id integer NOT NULL,
    seat_id integer NOT NULL,
    passenger_id integer NOT NULL,
    departure_station_id integer NOT NULL,
    arrival_station_id integer NOT NULL,
    price numeric(10,2) NOT NULL,
    status character varying(20) NOT NULL,
    purchase_date timestamp without time zone DEFAULT now() NOT NULL,
    cashier_id integer,
    user_id integer,
    CONSTRAINT ck_ticket_price_non_negative CHECK ((price >= (0)::numeric)),
    CONSTRAINT ck_ticket_status CHECK (((status)::text = ANY (ARRAY[('Оформлен'::character varying)::text, ('Оплачен'::character varying)::text, ('Возвращен'::character varying)::text, ('Поездка завершена'::character varying)::text])))
);


--
-- Name: tickets_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.tickets_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tickets_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.tickets_id_seq OWNED BY public.tickets.id;


--
-- Name: trains; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.trains (
    id integer NOT NULL,
    train_number character varying(10) NOT NULL,
    category character varying(30) NOT NULL,
    CONSTRAINT ck_train_category CHECK (((category)::text = ANY (ARRAY[('Фирменный'::character varying)::text, ('Скорый'::character varying)::text, ('Скоростной'::character varying)::text, ('Пригородный'::character varying)::text])))
);


--
-- Name: trains_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.trains_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: trains_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.trains_id_seq OWNED BY public.trains.id;


--
-- Name: trip_seats; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.trip_seats (
    id integer NOT NULL,
    trip_id integer NOT NULL,
    carriage_id integer NOT NULL,
    seat_number integer NOT NULL,
    is_occupied boolean NOT NULL,
    CONSTRAINT ck_seat_num_positive CHECK ((seat_number > 0))
);


--
-- Name: trip_seats_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.trip_seats_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: trip_seats_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.trip_seats_id_seq OWNED BY public.trip_seats.id;


--
-- Name: trips; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.trips (
    id integer NOT NULL,
    route_id integer NOT NULL,
    train_id integer NOT NULL,
    planned_departure timestamp without time zone NOT NULL,
    planned_arrival timestamp without time zone NOT NULL,
    actual_departure timestamp without time zone,
    actual_arrival timestamp without time zone,
    status character varying(20) NOT NULL,
    CONSTRAINT ck_trip_dates CHECK ((planned_arrival > planned_departure)),
    CONSTRAINT ck_trip_status CHECK (((status)::text = ANY (ARRAY[('По расписанию'::character varying)::text, ('Задержан'::character varying)::text, ('Отправлен'::character varying)::text, ('Прибыл'::character varying)::text, ('Отменен'::character varying)::text])))
);


--
-- Name: trips_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.trips_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: trips_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.trips_id_seq OWNED BY public.trips.id;


--
-- Name: users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.users (
    id integer NOT NULL,
    login character varying(50) NOT NULL,
    password_hash character varying(255) NOT NULL,
    role character varying(20) NOT NULL,
    full_name character varying(150) NOT NULL,
    CONSTRAINT ck_user_role CHECK (((role)::text = ANY (ARRAY[('admin'::character varying)::text, ('cashier'::character varying)::text, ('dispatcher'::character varying)::text, ('passenger'::character varying)::text])))
);


--
-- Name: users_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.users_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: users_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.users_id_seq OWNED BY public.users.id;


--
-- Name: carriages id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.carriages ALTER COLUMN id SET DEFAULT nextval('public.carriages_id_seq'::regclass);


--
-- Name: passengers id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passengers ALTER COLUMN id SET DEFAULT nextval('public.passengers_id_seq'::regclass);


--
-- Name: route_stops id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops ALTER COLUMN id SET DEFAULT nextval('public.route_stops_id_seq'::regclass);


--
-- Name: routes id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routes ALTER COLUMN id SET DEFAULT nextval('public.routes_id_seq'::regclass);


--
-- Name: stations id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations ALTER COLUMN id SET DEFAULT nextval('public.stations_id_seq'::regclass);


--
-- Name: tickets id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets ALTER COLUMN id SET DEFAULT nextval('public.tickets_id_seq'::regclass);


--
-- Name: trains id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trains ALTER COLUMN id SET DEFAULT nextval('public.trains_id_seq'::regclass);


--
-- Name: trip_seats id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trip_seats ALTER COLUMN id SET DEFAULT nextval('public.trip_seats_id_seq'::regclass);


--
-- Name: trips id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trips ALTER COLUMN id SET DEFAULT nextval('public.trips_id_seq'::regclass);


--
-- Name: users id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users ALTER COLUMN id SET DEFAULT nextval('public.users_id_seq'::regclass);


--
-- Data for Name: alembic_version; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.alembic_version (version_num) FROM stdin;
34f4673b1cc5
\.


--
-- Data for Name: carriages; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.carriages (id, train_id, carriage_number, carriage_type, service_class, seats_count, price_coeff) FROM stdin;
1	1	1	Купе	2К	18	1.50
2	1	2	Плацкарт	3П	27	1.00
3	2	1	Сидячий	2С	30	0.80
4	3	1	Купе	2К	36	1.45
5	3	2	Плацкарт	3П	54	1.00
6	3	3	Плацкарт	3П	54	1.00
7	3	4	Плацкарт	3П	54	1.00
8	4	1	Сидячий	1С	48	1.60
9	4	2	Сидячий	2С	66	1.10
10	4	3	Сидячий	2С	66	1.10
11	4	4	Сидячий	2С	66	1.10
12	5	1	СВ	1Б	18	2.30
13	5	2	Купе	2К	36	1.50
14	5	3	Купе	2К	36	1.50
15	5	4	Плацкарт	3П	54	1.00
16	6	1	СВ	1Б	18	2.50
17	6	2	Купе	2К	36	1.60
18	6	3	Купе	2К	36	1.60
19	6	4	Плацкарт	3П	54	1.05
20	7	1	Купе	2К	36	1.40
21	7	2	Купе	2К	36	1.40
22	7	3	Плацкарт	3П	54	1.00
23	7	4	Плацкарт	3П	54	1.00
24	8	1	Купе	2К	36	1.50
25	8	2	Плацкарт	3П	54	1.00
26	8	3	Плацкарт	3П	54	1.00
27	8	4	Плацкарт	3П	54	1.00
28	9	1	Сидячий	3О	60	0.85
29	9	2	Сидячий	3О	60	0.85
30	9	3	Сидячий	3О	60	0.85
\.


--
-- Data for Name: passengers; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.passengers (id, full_name, doc_series_number, birth_date, phone, email) FROM stdin;
1	Иванов Иван Иванович	5319 952263	2002-05-10	\N	\N
3	Петров Алексей Сергеевич	5319 410288	1994-05-12	\N	\N
4	Соколова Анна Дмитриевна	5318 774120	1998-11-03	\N	\N
5	Волков Дмитрий Олегович	5317 902311	1990-02-19	\N	\N
6	Морозова Елена Викторовна	5320 118452	1996-08-27	\N	\N
7	Кузнецов Павел Андреевич	5319 663019	1992-01-14	\N	\N
8	Новикова Ольга Игоревна	5316 550912	2000-07-09	\N	\N
9	Орлов Артём Сергеевич	5319 881204	1993-04-18	\N	\N
10	Белова Мария Андреевна	5318 334910	1999-09-21	\N	\N
11	Громов Илья Дмитриевич	5317 602184	1989-12-02	\N	\N
12	Тарасова Дарья Олеговна	5320 741905	1997-03-11	\N	\N
13	Киселёв Никита Павлович	5319 129843	1995-06-29	\N	\N
14	Фёдорова Анастасия Игоревна	5316 958231	2001-10-05	\N	\N
15	Лебедев Максим Романович	5321 440118	1991-07-16	\N	\N
16	Павлова Екатерина Сергеевна	5318 619027	1998-01-28	\N	\N
17	Савельев Роман Андреевич	5319 201488	1992-03-15	\N	\N
18	Воробьёва Ирина Сергеевна	5318 773019	1998-06-22	\N	\N
19	Зайцев Денис Олегович	5317 440912	1988-11-10	\N	\N
20	Калинина Светлана Викторовна	5320 882134	1996-01-04	\N	\N
21	Макаров Олег Дмитриевич	5319 551209	1994-09-19	\N	\N
22	Голубева Юлия Павловна	5316 309841	2000-12-27	\N	\N
23	Сорокин Виктор Николаевич	5321 664028	1991-05-08	\N	\N
24	Ларионова Анна Сергеевна	5318 904112	1997-02-14	\N	\N
25	Иванов Иван Иванович	1234 567890	2002-05-10	\N	\N
\.


--
-- Data for Name: route_stops; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.route_stops (id, route_id, station_id, stop_order, distance_km, stop_duration_min) FROM stdin;
1	1	1	1	0	0
2	1	2	2	420	25
3	1	4	3	1470	0
4	2	1	1	0	0
5	2	2	2	420	0
6	3	9	1	0	0
7	3	2	2	1054	25
8	3	14	3	1462	0
9	4	9	1	0	0
10	4	23	2	856	20
11	4	2	3	1298	30
12	4	14	4	1716	25
13	4	25	5	2043	0
14	5	9	1	0	0
15	5	11	2	650	0
16	6	9	1	0	0
17	6	12	2	442	15
18	6	13	3	793	0
19	7	9	1	0	0
20	7	20	2	588	15
21	7	21	3	1223	20
22	7	22	4	1762	0
23	8	2	1	0	0
24	8	15	2	524	20
25	8	17	3	987	25
26	8	16	4	1236	0
27	9	16	1	0	0
28	9	18	2	326	15
29	9	19	3	1524	0
30	10	14	1	0	0
31	10	25	2	327	0
\.


--
-- Data for Name: routes; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.routes (id, route_code, name, base_tariff_per_km) FROM stdin;
1	031У	Оренбург — Москва Казанская	2.80
2	105Ж	Оренбург — Самара	2.50
3	R-031	Москва — Оренбург («Оренбуржье»)	3.20
4	R-137	Москва — Самара — Оренбург — Орск	2.75
5	R-755	Москва — Санкт-Петербург («Сапсан»)	4.50
6	R-001	Москва — Нижний Новгород — Казань	3.40
7	R-102	Москва — Воронеж — Ростов-на-Дону — Адлер	3.60
8	R-059	Самара — Уфа — Челябинск — Екатеринбург	2.90
9	R-013	Екатеринбург — Тюмень — Новосибирск	3.10
10	R-669	Оренбург — Орск (Экспресс)	2.10
\.


--
-- Data for Name: stations; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.stations (id, esr_code, name, city, region) FROM stdin;
1	810100	Оренбург	Оренбург	Оренбургская область
2	657005	Самара	Самара	Самарская область
3	250000	Казань-Пасс.	Казань	Республика Татарстан
4	193101	Москва Казанская	Москва	Москва
9	191602	Москва-Пассажирская-Казанская	Москва	Москва
10	194102	Москва-Пассажирская-Курская	Москва	Москва
11	031807	Санкт-Петербург-Главный	Санкт-Петербург	Санкт-Петербург
12	260101	Нижний Новгород-Московский	Нижний Новгород	Нижегородская область
13	250002	Казань-Пассажирская	Казань	Республика Татарстан
14	810002	Оренбург	Оренбург	Оренбургская область
15	650005	Уфа	Уфа	Республика Башкортостан
16	780102	Екатеринбург-Пассажирский	Екатеринбург	Свердловская область
17	800001	Челябинск-Главный	Челябинск	Челябинская область
18	830001	Тюмень	Тюмень	Тюменская область
19	850001	Новосибирск-Главный	Новосибирск	Новосибирская область
20	580009	Воронеж-1	Воронеж	Воронежская область
21	510105	Ростов-Главный	Ростов-на-Дону	Ростовская область
22	530007	Адлер	Сочи	Краснодарский край
23	620006	Саратов-1-Пассажирский	Саратов	Саратовская область
24	610004	Волгоград-1	Волгоград	Волгоградская область
25	814408	Орск	Орск	Оренбургская область
26	123456	Моя	Оренбург	Оренбургская обл.
\.


--
-- Data for Name: tickets; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.tickets (id, trip_id, seat_id, passenger_id, departure_station_id, arrival_station_id, price, status, purchase_date, cashier_id, user_id) FROM stdin;
8	1	5	7	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	1	1
4	1	1	3	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	2	\N
5	1	2	4	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	2	\N
6	1	3	5	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	1	\N
7	1	4	6	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	2	\N
9	1	6	8	1	4	1575.00	Оплачен	2026-12-18 23:16:46.774584	2	\N
10	2	46	9	4	11	4200.00	Оплачен	2026-12-18 23:18:14.397935	2	\N
11	3	76	10	1	25	1480.00	Оплачен	2026-12-18 23:18:14.397935	1	\N
12	4	121	11	4	2	2650.00	Оплачен	2026-12-18 23:18:14.397935	2	\N
13	6	166	12	15	16	2190.00	Оплачен	2026-12-18 23:18:14.397935	2	\N
14	7	196	13	4	12	2340.00	Оплачен	2026-12-18 23:18:14.397935	1	\N
15	8	241	14	20	22	3890.00	Оплачен	2026-12-18 23:18:14.397935	2	\N
16	9	271	15	4	11	4150.00	Оплачен	2026-12-18 23:18:14.397935	1	\N
17	10	316	16	16	18	2780.00	Оплачен	2026-12-18 23:18:14.397935	2	\N
18	11	361	17	9	14	3450.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
19	12	406	18	9	25	2290.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
20	13	604	19	9	25	2890.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
21	14	802	20	9	11	1120.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
22	15	1048	21	9	11	3640.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
23	16	1294	22	9	11	3980.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
24	17	1540	23	9	13	2540.00	Оплачен	2026-12-18 23:20:00.792541	2	\N
25	19	1828	22	9	22	3980.00	Оплачен	2026-12-18 23:22:10.622772	2	\N
26	20	1972	18	9	22	2290.00	Оплачен	2026-12-18 23:22:10.622772	2	\N
27	21	2116	19	2	16	2890.00	Оплачен	2026-12-18 23:22:10.622772	2	\N
28	22	2296	20	2	16	1120.00	Оплачен	2026-12-18 23:22:10.622772	2	\N
29	23	2476	23	16	19	3120.00	Оплачен	2026-12-18 23:23:00.800244	2	\N
30	24	2674	24	14	25	1290.00	Оплачен	2026-12-18 23:23:00.800244	2	\N
1	9	278	1	1	2	1575.00	Возвращен	2026-11-27 23:46:52.719622	1	\N
31	26	3039	25	9	11	4387.50	Возвращен	2026-12-23 00:22:03.04322	\N	6
\.


--
-- Data for Name: trains; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.trains (id, train_number, category) FROM stdin;
1	031У	Фирменный
2	105Ж	Скорый
3	137У	Скорый
4	755А	Скоростной
5	001Г	Фирменный
6	102С	Фирменный
7	059У	Скорый
8	013Е	Скорый
9	6697	Пригородный
\.


--
-- Data for Name: trip_seats; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.trip_seats (id, trip_id, carriage_id, seat_number, is_occupied) FROM stdin;
317	10	1	2	f
318	10	1	3	f
319	10	1	4	f
320	10	1	5	f
321	10	1	6	f
322	10	1	7	f
323	10	1	8	f
324	10	1	9	f
325	10	1	10	f
326	10	1	11	f
327	10	1	12	f
328	10	1	13	f
329	10	1	14	f
330	10	1	15	f
331	10	1	16	f
332	10	1	17	f
333	10	1	18	f
334	10	2	1	f
335	10	2	2	f
336	10	2	3	f
337	10	2	4	f
338	10	2	5	f
339	10	2	6	f
340	10	2	7	f
341	10	2	8	f
342	10	2	9	f
343	10	2	10	f
344	10	2	11	f
345	10	2	12	f
346	10	2	13	f
347	10	2	14	f
348	10	2	15	f
349	10	2	16	f
350	10	2	17	f
351	10	2	18	f
352	10	2	19	f
353	10	2	20	f
354	10	2	21	f
355	10	2	22	f
356	10	2	23	f
357	10	2	24	f
358	10	2	25	f
359	10	2	26	f
360	10	2	27	f
362	11	1	2	f
363	11	1	3	f
364	11	1	4	f
365	11	1	5	f
366	11	1	6	f
367	11	1	7	f
368	11	1	8	f
369	11	1	9	f
370	11	1	10	f
371	11	1	11	f
372	11	1	12	f
373	11	1	13	f
374	11	1	14	f
375	11	1	15	f
376	11	1	16	f
377	11	1	17	f
378	11	1	18	f
379	11	2	1	f
380	11	2	2	f
381	11	2	3	f
382	11	2	4	f
383	11	2	5	f
384	11	2	6	f
385	11	2	7	f
386	11	2	8	f
387	11	2	9	f
388	11	2	10	f
389	11	2	11	f
390	11	2	12	f
391	11	2	13	f
392	11	2	14	f
393	11	2	15	f
394	11	2	16	f
395	11	2	17	f
396	11	2	18	f
397	11	2	19	f
398	11	2	20	f
399	11	2	21	f
400	11	2	22	f
401	11	2	23	f
402	11	2	24	f
403	11	2	25	f
404	11	2	26	f
405	11	2	27	f
407	12	4	2	f
408	12	4	3	f
409	12	4	4	f
410	12	4	5	f
411	12	4	6	f
412	12	4	7	f
413	12	4	8	f
414	12	4	9	f
415	12	4	10	f
416	12	4	11	f
417	12	4	12	f
418	12	4	13	f
419	12	4	14	f
420	12	4	15	f
421	12	4	16	f
422	12	4	17	f
423	12	4	18	f
424	12	4	19	f
425	12	4	20	f
426	12	4	21	f
427	12	4	22	f
428	12	4	23	f
429	12	4	24	f
430	12	4	25	f
431	12	4	26	f
432	12	4	27	f
433	12	4	28	f
434	12	4	29	f
435	12	4	30	f
436	12	4	31	f
437	12	4	32	f
438	12	4	33	f
439	12	4	34	f
440	12	4	35	f
441	12	4	36	f
442	12	5	1	f
443	12	5	2	f
444	12	5	3	f
445	12	5	4	f
446	12	5	5	f
447	12	5	6	f
448	12	5	7	f
449	12	5	8	f
450	12	5	9	f
451	12	5	10	f
452	12	5	11	f
453	12	5	12	f
454	12	5	13	f
455	12	5	14	f
456	12	5	15	f
457	12	5	16	f
458	12	5	17	f
459	12	5	18	f
460	12	5	19	f
461	12	5	20	f
462	12	5	21	f
463	12	5	22	f
464	12	5	23	f
465	12	5	24	f
466	12	5	25	f
467	12	5	26	f
468	12	5	27	f
469	12	5	28	f
470	12	5	29	f
471	12	5	30	f
278	9	1	8	f
472	12	5	31	f
473	12	5	32	f
474	12	5	33	f
475	12	5	34	f
476	12	5	35	f
477	12	5	36	f
478	12	5	37	f
479	12	5	38	f
480	12	5	39	f
481	12	5	40	f
482	12	5	41	f
483	12	5	42	f
484	12	5	43	f
485	12	5	44	f
486	12	5	45	f
487	12	5	46	f
488	12	5	47	f
489	12	5	48	f
490	12	5	49	f
491	12	5	50	f
492	12	5	51	f
493	12	5	52	f
494	12	5	53	f
495	12	5	54	f
496	12	6	1	f
497	12	6	2	f
498	12	6	3	f
499	12	6	4	f
500	12	6	5	f
501	12	6	6	f
502	12	6	7	f
503	12	6	8	f
504	12	6	9	f
505	12	6	10	f
506	12	6	11	f
507	12	6	12	f
508	12	6	13	f
509	12	6	14	f
510	12	6	15	f
511	12	6	16	f
512	12	6	17	f
513	12	6	18	f
514	12	6	19	f
515	12	6	20	f
516	12	6	21	f
517	12	6	22	f
518	12	6	23	f
519	12	6	24	f
520	12	6	25	f
521	12	6	26	f
522	12	6	27	f
523	12	6	28	f
524	12	6	29	f
525	12	6	30	f
526	12	6	31	f
527	12	6	32	f
528	12	6	33	f
529	12	6	34	f
530	12	6	35	f
531	12	6	36	f
532	12	6	37	f
533	12	6	38	f
534	12	6	39	f
535	12	6	40	f
536	12	6	41	f
537	12	6	42	f
538	12	6	43	f
539	12	6	44	f
540	12	6	45	f
541	12	6	46	f
542	12	6	47	f
543	12	6	48	f
544	12	6	49	f
545	12	6	50	f
546	12	6	51	f
547	12	6	52	f
548	12	6	53	f
549	12	6	54	f
550	12	7	1	f
551	12	7	2	f
552	12	7	3	f
553	12	7	4	f
554	12	7	5	f
555	12	7	6	f
556	12	7	7	f
557	12	7	8	f
558	12	7	9	f
559	12	7	10	f
150	4	2	12	f
151	4	2	13	f
152	4	2	14	f
560	12	7	11	f
561	12	7	12	f
562	12	7	13	f
563	12	7	14	f
564	12	7	15	f
565	12	7	16	f
566	12	7	17	f
567	12	7	18	f
568	12	7	19	f
569	12	7	20	f
570	12	7	21	f
571	12	7	22	f
572	12	7	23	f
573	12	7	24	f
574	12	7	25	f
575	12	7	26	f
576	12	7	27	f
577	12	7	28	f
578	12	7	29	f
579	12	7	30	f
580	12	7	31	f
581	12	7	32	f
582	12	7	33	f
583	12	7	34	f
584	12	7	35	f
585	12	7	36	f
586	12	7	37	f
587	12	7	38	f
588	12	7	39	f
589	12	7	40	f
590	12	7	41	f
591	12	7	42	f
592	12	7	43	f
593	12	7	44	f
594	12	7	45	f
595	12	7	46	f
596	12	7	47	f
597	12	7	48	f
598	12	7	49	f
599	12	7	50	f
600	12	7	51	f
601	12	7	52	f
602	12	7	53	f
603	12	7	54	f
605	13	4	2	f
606	13	4	3	f
607	13	4	4	f
608	13	4	5	f
609	13	4	6	f
610	13	4	7	f
611	13	4	8	f
612	13	4	9	f
613	13	4	10	f
614	13	4	11	f
615	13	4	12	f
616	13	4	13	f
617	13	4	14	f
618	13	4	15	f
619	13	4	16	f
620	13	4	17	f
621	13	4	18	f
622	13	4	19	f
623	13	4	20	f
306	9	2	18	f
624	13	4	21	f
625	13	4	22	f
626	13	4	23	f
627	13	4	24	f
628	13	4	25	f
629	13	4	26	f
630	13	4	27	f
7	1	1	7	f
8	1	1	8	f
9	1	1	9	f
10	1	1	10	f
11	1	1	11	f
12	1	1	12	f
13	1	1	13	f
14	1	1	14	f
15	1	1	15	f
16	1	1	16	f
17	1	1	17	f
18	1	1	18	f
19	1	2	1	f
20	1	2	2	f
21	1	2	3	f
22	1	2	4	f
23	1	2	5	f
24	1	2	6	f
25	1	2	7	f
26	1	2	8	f
27	1	2	9	f
28	1	2	10	f
29	1	2	11	f
30	1	2	12	f
31	1	2	13	f
32	1	2	14	f
33	1	2	15	f
34	1	2	16	f
35	1	2	17	f
36	1	2	18	f
37	1	2	19	f
38	1	2	20	f
39	1	2	21	f
40	1	2	22	f
41	1	2	23	f
42	1	2	24	f
43	1	2	25	f
44	1	2	26	f
45	1	2	27	f
47	2	3	2	f
48	2	3	3	f
49	2	3	4	f
50	2	3	5	f
51	2	3	6	f
52	2	3	7	f
53	2	3	8	f
54	2	3	9	f
55	2	3	10	f
56	2	3	11	f
57	2	3	12	f
58	2	3	13	f
59	2	3	14	f
60	2	3	15	f
61	2	3	16	f
62	2	3	17	f
63	2	3	18	f
64	2	3	19	f
65	2	3	20	f
66	2	3	21	f
67	2	3	22	f
68	2	3	23	f
69	2	3	24	f
70	2	3	25	f
71	2	3	26	f
72	2	3	27	f
73	2	3	28	f
74	2	3	29	f
75	2	3	30	f
78	3	1	3	f
79	3	1	4	f
80	3	1	5	f
81	3	1	6	f
82	3	1	7	f
83	3	1	8	f
84	3	1	9	f
85	3	1	10	f
86	3	1	11	f
87	3	1	12	f
88	3	1	13	f
89	3	1	14	f
90	3	1	15	f
91	3	1	16	f
92	3	1	17	f
93	3	1	18	f
94	3	2	1	f
95	3	2	2	f
96	3	2	3	f
97	3	2	4	f
98	3	2	5	f
99	3	2	6	f
100	3	2	7	f
101	3	2	8	f
102	3	2	9	f
103	3	2	10	f
104	3	2	11	f
105	3	2	12	f
106	3	2	13	f
107	3	2	14	f
108	3	2	15	f
109	3	2	16	f
110	3	2	17	f
111	3	2	18	f
112	3	2	19	f
113	3	2	20	f
114	3	2	21	f
115	3	2	22	f
116	3	2	23	f
117	3	2	24	f
118	3	2	25	f
119	3	2	26	f
120	3	2	27	f
305	9	2	17	f
131	4	1	11	f
128	4	1	8	f
77	3	1	2	f
122	4	1	2	f
123	4	1	3	f
124	4	1	4	f
125	4	1	5	f
126	4	1	6	f
127	4	1	7	f
129	4	1	9	f
130	4	1	10	f
132	4	1	12	f
133	4	1	13	f
134	4	1	14	f
135	4	1	15	f
136	4	1	16	f
137	4	1	17	f
138	4	1	18	f
139	4	2	1	f
140	4	2	2	f
141	4	2	3	f
142	4	2	4	f
143	4	2	5	f
144	4	2	6	f
145	4	2	7	f
146	4	2	8	f
147	4	2	9	f
148	4	2	10	f
149	4	2	11	f
307	9	2	19	f
46	2	3	1	t
76	3	1	1	t
308	9	2	20	f
153	4	2	15	f
154	4	2	16	f
155	4	2	17	f
156	4	2	18	f
157	4	2	19	f
158	4	2	20	f
159	4	2	21	f
160	4	2	22	f
161	4	2	23	f
162	4	2	24	f
163	4	2	25	f
164	4	2	26	f
165	4	2	27	f
167	6	3	2	f
168	6	3	3	f
169	6	3	4	f
170	6	3	5	f
171	6	3	6	f
172	6	3	7	f
173	6	3	8	f
174	6	3	9	f
175	6	3	10	f
176	6	3	11	f
177	6	3	12	f
178	6	3	13	f
179	6	3	14	f
180	6	3	15	f
181	6	3	16	f
182	6	3	17	f
183	6	3	18	f
184	6	3	19	f
185	6	3	20	f
186	6	3	21	f
187	6	3	22	f
188	6	3	23	f
189	6	3	24	f
190	6	3	25	f
191	6	3	26	f
192	6	3	27	f
193	6	3	28	f
194	6	3	29	f
195	6	3	30	f
197	7	1	2	f
198	7	1	3	f
199	7	1	4	f
200	7	1	5	f
201	7	1	6	f
203	7	1	8	f
204	7	1	9	f
205	7	1	10	f
206	7	1	11	f
207	7	1	12	f
208	7	1	13	f
209	7	1	14	f
210	7	1	15	f
211	7	1	16	f
212	7	1	17	f
213	7	1	18	f
214	7	2	1	f
215	7	2	2	f
216	7	2	3	f
217	7	2	4	f
218	7	2	5	f
219	7	2	6	f
220	7	2	7	f
221	7	2	8	f
222	7	2	9	f
223	7	2	10	f
224	7	2	11	f
225	7	2	12	f
226	7	2	13	f
227	7	2	14	f
228	7	2	15	f
229	7	2	16	f
230	7	2	17	f
231	7	2	18	f
232	7	2	19	f
233	7	2	20	f
234	7	2	21	f
235	7	2	22	f
236	7	2	23	f
237	7	2	24	f
238	7	2	25	f
239	7	2	26	f
240	7	2	27	f
202	7	1	7	f
242	8	3	2	f
243	8	3	3	f
244	8	3	4	f
245	8	3	5	f
246	8	3	6	f
247	8	3	7	f
248	8	3	8	f
250	8	3	10	f
251	8	3	11	f
252	8	3	12	f
253	8	3	13	f
254	8	3	14	f
255	8	3	15	f
256	8	3	16	f
257	8	3	17	f
258	8	3	18	f
259	8	3	19	f
260	8	3	20	f
261	8	3	21	f
262	8	3	22	f
263	8	3	23	f
264	8	3	24	f
265	8	3	25	f
266	8	3	26	f
267	8	3	27	f
268	8	3	28	f
269	8	3	29	f
270	8	3	30	f
249	8	3	9	f
272	9	1	2	f
273	9	1	3	f
274	9	1	4	f
275	9	1	5	f
276	9	1	6	f
277	9	1	7	f
279	9	1	9	f
280	9	1	10	f
281	9	1	11	f
282	9	1	12	f
283	9	1	13	f
284	9	1	14	f
285	9	1	15	f
286	9	1	16	f
287	9	1	17	f
288	9	1	18	f
289	9	2	1	f
290	9	2	2	f
291	9	2	3	f
292	9	2	4	f
293	9	2	5	f
294	9	2	6	f
295	9	2	7	f
296	9	2	8	f
297	9	2	9	f
298	9	2	10	f
299	9	2	11	f
300	9	2	12	f
301	9	2	13	f
302	9	2	14	f
303	9	2	15	f
304	9	2	16	f
309	9	2	21	f
310	9	2	22	f
311	9	2	23	f
312	9	2	24	f
313	9	2	25	f
314	9	2	26	f
315	9	2	27	f
631	13	4	28	f
632	13	4	29	f
633	13	4	30	f
634	13	4	31	f
635	13	4	32	f
636	13	4	33	f
637	13	4	34	f
638	13	4	35	f
639	13	4	36	f
640	13	5	1	f
641	13	5	2	f
642	13	5	3	f
643	13	5	4	f
644	13	5	5	f
645	13	5	6	f
646	13	5	7	f
647	13	5	8	f
648	13	5	9	f
649	13	5	10	f
650	13	5	11	f
651	13	5	12	f
652	13	5	13	f
653	13	5	14	f
654	13	5	15	f
655	13	5	16	f
656	13	5	17	f
657	13	5	18	f
658	13	5	19	f
659	13	5	20	f
660	13	5	21	f
661	13	5	22	f
662	13	5	23	f
663	13	5	24	f
664	13	5	25	f
665	13	5	26	f
666	13	5	27	f
667	13	5	28	f
668	13	5	29	f
669	13	5	30	f
670	13	5	31	f
671	13	5	32	f
672	13	5	33	f
673	13	5	34	f
674	13	5	35	f
675	13	5	36	f
676	13	5	37	f
677	13	5	38	f
678	13	5	39	f
679	13	5	40	f
680	13	5	41	f
681	13	5	42	f
682	13	5	43	f
683	13	5	44	f
684	13	5	45	f
685	13	5	46	f
686	13	5	47	f
687	13	5	48	f
688	13	5	49	f
689	13	5	50	f
690	13	5	51	f
691	13	5	52	f
692	13	5	53	f
693	13	5	54	f
694	13	6	1	f
695	13	6	2	f
696	13	6	3	f
697	13	6	4	f
698	13	6	5	f
699	13	6	6	f
700	13	6	7	f
701	13	6	8	f
702	13	6	9	f
703	13	6	10	f
704	13	6	11	f
705	13	6	12	f
706	13	6	13	f
707	13	6	14	f
708	13	6	15	f
709	13	6	16	f
710	13	6	17	f
711	13	6	18	f
712	13	6	19	f
713	13	6	20	f
714	13	6	21	f
715	13	6	22	f
716	13	6	23	f
717	13	6	24	f
718	13	6	25	f
719	13	6	26	f
720	13	6	27	f
721	13	6	28	f
722	13	6	29	f
723	13	6	30	f
724	13	6	31	f
725	13	6	32	f
726	13	6	33	f
727	13	6	34	f
728	13	6	35	f
729	13	6	36	f
730	13	6	37	f
731	13	6	38	f
732	13	6	39	f
733	13	6	40	f
734	13	6	41	f
735	13	6	42	f
736	13	6	43	f
737	13	6	44	f
738	13	6	45	f
739	13	6	46	f
740	13	6	47	f
741	13	6	48	f
742	13	6	49	f
743	13	6	50	f
744	13	6	51	f
745	13	6	52	f
746	13	6	53	f
747	13	6	54	f
748	13	7	1	f
749	13	7	2	f
750	13	7	3	f
751	13	7	4	f
752	13	7	5	f
753	13	7	6	f
754	13	7	7	f
755	13	7	8	f
756	13	7	9	f
757	13	7	10	f
758	13	7	11	f
759	13	7	12	f
760	13	7	13	f
761	13	7	14	f
762	13	7	15	f
763	13	7	16	f
764	13	7	17	f
765	13	7	18	f
766	13	7	19	f
767	13	7	20	f
768	13	7	21	f
769	13	7	22	f
770	13	7	23	f
771	13	7	24	f
772	13	7	25	f
773	13	7	26	f
774	13	7	27	f
775	13	7	28	f
776	13	7	29	f
777	13	7	30	f
778	13	7	31	f
779	13	7	32	f
780	13	7	33	f
781	13	7	34	f
782	13	7	35	f
783	13	7	36	f
784	13	7	37	f
785	13	7	38	f
786	13	7	39	f
787	13	7	40	f
788	13	7	41	f
789	13	7	42	f
790	13	7	43	f
791	13	7	44	f
792	13	7	45	f
793	13	7	46	f
794	13	7	47	f
795	13	7	48	f
796	13	7	49	f
797	13	7	50	f
798	13	7	51	f
799	13	7	52	f
800	13	7	53	f
801	13	7	54	f
803	14	8	2	f
804	14	8	3	f
805	14	8	4	f
806	14	8	5	f
807	14	8	6	f
808	14	8	7	f
809	14	8	8	f
810	14	8	9	f
811	14	8	10	f
812	14	8	11	f
813	14	8	12	f
814	14	8	13	f
815	14	8	14	f
816	14	8	15	f
817	14	8	16	f
818	14	8	17	f
819	14	8	18	f
820	14	8	19	f
821	14	8	20	f
822	14	8	21	f
823	14	8	22	f
824	14	8	23	f
825	14	8	24	f
826	14	8	25	f
827	14	8	26	f
828	14	8	27	f
829	14	8	28	f
830	14	8	29	f
831	14	8	30	f
832	14	8	31	f
833	14	8	32	f
834	14	8	33	f
835	14	8	34	f
836	14	8	35	f
837	14	8	36	f
838	14	8	37	f
839	14	8	38	f
840	14	8	39	f
841	14	8	40	f
842	14	8	41	f
843	14	8	42	f
844	14	8	43	f
845	14	8	44	f
846	14	8	45	f
847	14	8	46	f
848	14	8	47	f
849	14	8	48	f
850	14	9	1	f
851	14	9	2	f
852	14	9	3	f
853	14	9	4	f
854	14	9	5	f
855	14	9	6	f
856	14	9	7	f
857	14	9	8	f
858	14	9	9	f
859	14	9	10	f
860	14	9	11	f
861	14	9	12	f
862	14	9	13	f
863	14	9	14	f
864	14	9	15	f
865	14	9	16	f
866	14	9	17	f
867	14	9	18	f
868	14	9	19	f
869	14	9	20	f
870	14	9	21	f
871	14	9	22	f
872	14	9	23	f
873	14	9	24	f
874	14	9	25	f
875	14	9	26	f
876	14	9	27	f
877	14	9	28	f
878	14	9	29	f
879	14	9	30	f
880	14	9	31	f
881	14	9	32	f
882	14	9	33	f
883	14	9	34	f
884	14	9	35	f
885	14	9	36	f
886	14	9	37	f
887	14	9	38	f
888	14	9	39	f
889	14	9	40	f
890	14	9	41	f
891	14	9	42	f
892	14	9	43	f
893	14	9	44	f
894	14	9	45	f
895	14	9	46	f
896	14	9	47	f
897	14	9	48	f
898	14	9	49	f
899	14	9	50	f
900	14	9	51	f
901	14	9	52	f
902	14	9	53	f
903	14	9	54	f
904	14	9	55	f
905	14	9	56	f
906	14	9	57	f
907	14	9	58	f
908	14	9	59	f
909	14	9	60	f
910	14	9	61	f
911	14	9	62	f
912	14	9	63	f
913	14	9	64	f
914	14	9	65	f
915	14	9	66	f
916	14	10	1	f
917	14	10	2	f
918	14	10	3	f
919	14	10	4	f
920	14	10	5	f
921	14	10	6	f
922	14	10	7	f
923	14	10	8	f
924	14	10	9	f
925	14	10	10	f
926	14	10	11	f
927	14	10	12	f
928	14	10	13	f
929	14	10	14	f
930	14	10	15	f
931	14	10	16	f
932	14	10	17	f
933	14	10	18	f
934	14	10	19	f
935	14	10	20	f
936	14	10	21	f
937	14	10	22	f
938	14	10	23	f
939	14	10	24	f
940	14	10	25	f
941	14	10	26	f
942	14	10	27	f
943	14	10	28	f
944	14	10	29	f
945	14	10	30	f
946	14	10	31	f
947	14	10	32	f
948	14	10	33	f
949	14	10	34	f
950	14	10	35	f
951	14	10	36	f
952	14	10	37	f
953	14	10	38	f
954	14	10	39	f
955	14	10	40	f
956	14	10	41	f
957	14	10	42	f
958	14	10	43	f
959	14	10	44	f
960	14	10	45	f
961	14	10	46	f
962	14	10	47	f
963	14	10	48	f
964	14	10	49	f
965	14	10	50	f
966	14	10	51	f
967	14	10	52	f
968	14	10	53	f
969	14	10	54	f
970	14	10	55	f
971	14	10	56	f
972	14	10	57	f
973	14	10	58	f
974	14	10	59	f
975	14	10	60	f
976	14	10	61	f
977	14	10	62	f
978	14	10	63	f
979	14	10	64	f
980	14	10	65	f
981	14	10	66	f
982	14	11	1	f
983	14	11	2	f
984	14	11	3	f
985	14	11	4	f
986	14	11	5	f
987	14	11	6	f
988	14	11	7	f
989	14	11	8	f
990	14	11	9	f
991	14	11	10	f
992	14	11	11	f
993	14	11	12	f
994	14	11	13	f
995	14	11	14	f
996	14	11	15	f
997	14	11	16	f
998	14	11	17	f
999	14	11	18	f
1000	14	11	19	f
1001	14	11	20	f
1002	14	11	21	f
1003	14	11	22	f
1004	14	11	23	f
1005	14	11	24	f
1006	14	11	25	f
1007	14	11	26	f
1008	14	11	27	f
1009	14	11	28	f
1010	14	11	29	f
1011	14	11	30	f
1012	14	11	31	f
1013	14	11	32	f
1014	14	11	33	f
1015	14	11	34	f
1016	14	11	35	f
1017	14	11	36	f
1018	14	11	37	f
1019	14	11	38	f
1020	14	11	39	f
1021	14	11	40	f
1022	14	11	41	f
1023	14	11	42	f
1024	14	11	43	f
1025	14	11	44	f
1026	14	11	45	f
1027	14	11	46	f
1028	14	11	47	f
1029	14	11	48	f
1030	14	11	49	f
1031	14	11	50	f
1032	14	11	51	f
1033	14	11	52	f
1034	14	11	53	f
1035	14	11	54	f
1036	14	11	55	f
1037	14	11	56	f
1038	14	11	57	f
1039	14	11	58	f
1040	14	11	59	f
1041	14	11	60	f
1042	14	11	61	f
1043	14	11	62	f
1044	14	11	63	f
1045	14	11	64	f
1046	14	11	65	f
1047	14	11	66	f
1049	15	8	2	f
1050	15	8	3	f
1051	15	8	4	f
1052	15	8	5	f
1053	15	8	6	f
1054	15	8	7	f
1055	15	8	8	f
1056	15	8	9	f
1057	15	8	10	f
1058	15	8	11	f
1059	15	8	12	f
1060	15	8	13	f
1061	15	8	14	f
1062	15	8	15	f
1063	15	8	16	f
1064	15	8	17	f
1065	15	8	18	f
1066	15	8	19	f
1067	15	8	20	f
1068	15	8	21	f
1069	15	8	22	f
1070	15	8	23	f
1071	15	8	24	f
1072	15	8	25	f
1073	15	8	26	f
1074	15	8	27	f
1075	15	8	28	f
1076	15	8	29	f
1077	15	8	30	f
1078	15	8	31	f
1079	15	8	32	f
1080	15	8	33	f
1081	15	8	34	f
1082	15	8	35	f
1083	15	8	36	f
1084	15	8	37	f
1085	15	8	38	f
1086	15	8	39	f
1087	15	8	40	f
1088	15	8	41	f
1089	15	8	42	f
1090	15	8	43	f
1091	15	8	44	f
1092	15	8	45	f
1093	15	8	46	f
1094	15	8	47	f
1095	15	8	48	f
1096	15	9	1	f
1097	15	9	2	f
1098	15	9	3	f
1099	15	9	4	f
1100	15	9	5	f
1101	15	9	6	f
1102	15	9	7	f
1103	15	9	8	f
1104	15	9	9	f
1105	15	9	10	f
1106	15	9	11	f
1107	15	9	12	f
1108	15	9	13	f
1109	15	9	14	f
1110	15	9	15	f
1111	15	9	16	f
1112	15	9	17	f
1113	15	9	18	f
1114	15	9	19	f
1115	15	9	20	f
1116	15	9	21	f
1117	15	9	22	f
1118	15	9	23	f
1119	15	9	24	f
1120	15	9	25	f
1121	15	9	26	f
1122	15	9	27	f
1123	15	9	28	f
1124	15	9	29	f
1125	15	9	30	f
1126	15	9	31	f
1127	15	9	32	f
1128	15	9	33	f
1129	15	9	34	f
1130	15	9	35	f
1131	15	9	36	f
1132	15	9	37	f
1133	15	9	38	f
1134	15	9	39	f
1135	15	9	40	f
1136	15	9	41	f
1137	15	9	42	f
1138	15	9	43	f
1139	15	9	44	f
1140	15	9	45	f
1141	15	9	46	f
1142	15	9	47	f
1143	15	9	48	f
1144	15	9	49	f
1145	15	9	50	f
1146	15	9	51	f
1147	15	9	52	f
1148	15	9	53	f
1149	15	9	54	f
1150	15	9	55	f
1151	15	9	56	f
1152	15	9	57	f
1153	15	9	58	f
1154	15	9	59	f
1155	15	9	60	f
1156	15	9	61	f
1157	15	9	62	f
1158	15	9	63	f
1159	15	9	64	f
1160	15	9	65	f
1161	15	9	66	f
1162	15	10	1	f
1163	15	10	2	f
1164	15	10	3	f
1165	15	10	4	f
1166	15	10	5	f
1167	15	10	6	f
1168	15	10	7	f
1169	15	10	8	f
1170	15	10	9	f
1171	15	10	10	f
1172	15	10	11	f
1173	15	10	12	f
1174	15	10	13	f
1175	15	10	14	f
1176	15	10	15	f
1177	15	10	16	f
1178	15	10	17	f
1179	15	10	18	f
1180	15	10	19	f
1181	15	10	20	f
1182	15	10	21	f
1183	15	10	22	f
1184	15	10	23	f
1185	15	10	24	f
1186	15	10	25	f
1187	15	10	26	f
1188	15	10	27	f
1189	15	10	28	f
1190	15	10	29	f
1191	15	10	30	f
1192	15	10	31	f
1193	15	10	32	f
1194	15	10	33	f
1195	15	10	34	f
1196	15	10	35	f
1197	15	10	36	f
1198	15	10	37	f
1199	15	10	38	f
1200	15	10	39	f
1201	15	10	40	f
1202	15	10	41	f
1203	15	10	42	f
1204	15	10	43	f
1205	15	10	44	f
1206	15	10	45	f
1207	15	10	46	f
1208	15	10	47	f
1209	15	10	48	f
1210	15	10	49	f
1211	15	10	50	f
1212	15	10	51	f
1213	15	10	52	f
1214	15	10	53	f
1215	15	10	54	f
1216	15	10	55	f
1217	15	10	56	f
1218	15	10	57	f
1219	15	10	58	f
1220	15	10	59	f
1221	15	10	60	f
1222	15	10	61	f
1223	15	10	62	f
1224	15	10	63	f
1225	15	10	64	f
1226	15	10	65	f
1227	15	10	66	f
1228	15	11	1	f
1229	15	11	2	f
1230	15	11	3	f
1231	15	11	4	f
1232	15	11	5	f
1233	15	11	6	f
1234	15	11	7	f
1235	15	11	8	f
1236	15	11	9	f
1237	15	11	10	f
1238	15	11	11	f
1239	15	11	12	f
1240	15	11	13	f
1241	15	11	14	f
1242	15	11	15	f
1243	15	11	16	f
1244	15	11	17	f
1245	15	11	18	f
1246	15	11	19	f
1247	15	11	20	f
1248	15	11	21	f
1249	15	11	22	f
1250	15	11	23	f
1251	15	11	24	f
1252	15	11	25	f
1253	15	11	26	f
1254	15	11	27	f
1255	15	11	28	f
1256	15	11	29	f
1257	15	11	30	f
1258	15	11	31	f
1259	15	11	32	f
1260	15	11	33	f
1261	15	11	34	f
1262	15	11	35	f
1263	15	11	36	f
1264	15	11	37	f
1265	15	11	38	f
1266	15	11	39	f
1267	15	11	40	f
1268	15	11	41	f
1269	15	11	42	f
1270	15	11	43	f
1271	15	11	44	f
1272	15	11	45	f
1273	15	11	46	f
1274	15	11	47	f
1275	15	11	48	f
1276	15	11	49	f
1277	15	11	50	f
1278	15	11	51	f
1279	15	11	52	f
1280	15	11	53	f
1281	15	11	54	f
1282	15	11	55	f
1283	15	11	56	f
1284	15	11	57	f
1285	15	11	58	f
1286	15	11	59	f
1287	15	11	60	f
1288	15	11	61	f
1289	15	11	62	f
1290	15	11	63	f
1291	15	11	64	f
1292	15	11	65	f
1293	15	11	66	f
1295	16	8	2	f
1296	16	8	3	f
1297	16	8	4	f
1298	16	8	5	f
1299	16	8	6	f
1300	16	8	7	f
1301	16	8	8	f
1302	16	8	9	f
1303	16	8	10	f
1304	16	8	11	f
1305	16	8	12	f
1306	16	8	13	f
1307	16	8	14	f
1308	16	8	15	f
1309	16	8	16	f
1310	16	8	17	f
1311	16	8	18	f
1312	16	8	19	f
1313	16	8	20	f
1314	16	8	21	f
1315	16	8	22	f
1316	16	8	23	f
1317	16	8	24	f
1318	16	8	25	f
1319	16	8	26	f
1320	16	8	27	f
1321	16	8	28	f
1322	16	8	29	f
1323	16	8	30	f
1324	16	8	31	f
1325	16	8	32	f
1326	16	8	33	f
1327	16	8	34	f
1328	16	8	35	f
1329	16	8	36	f
1330	16	8	37	f
1331	16	8	38	f
1332	16	8	39	f
1333	16	8	40	f
1334	16	8	41	f
1335	16	8	42	f
1336	16	8	43	f
1337	16	8	44	f
1338	16	8	45	f
1339	16	8	46	f
1340	16	8	47	f
1341	16	8	48	f
1342	16	9	1	f
1343	16	9	2	f
1344	16	9	3	f
1345	16	9	4	f
1346	16	9	5	f
1347	16	9	6	f
1348	16	9	7	f
1349	16	9	8	f
1350	16	9	9	f
1351	16	9	10	f
1352	16	9	11	f
1353	16	9	12	f
1354	16	9	13	f
1355	16	9	14	f
1356	16	9	15	f
1357	16	9	16	f
1358	16	9	17	f
1359	16	9	18	f
1360	16	9	19	f
1361	16	9	20	f
1362	16	9	21	f
1363	16	9	22	f
1364	16	9	23	f
1365	16	9	24	f
1366	16	9	25	f
1367	16	9	26	f
1368	16	9	27	f
1369	16	9	28	f
1370	16	9	29	f
1371	16	9	30	f
1372	16	9	31	f
1373	16	9	32	f
1374	16	9	33	f
1375	16	9	34	f
1376	16	9	35	f
1377	16	9	36	f
1378	16	9	37	f
1379	16	9	38	f
1380	16	9	39	f
1381	16	9	40	f
1382	16	9	41	f
1383	16	9	42	f
1384	16	9	43	f
1385	16	9	44	f
1386	16	9	45	f
1387	16	9	46	f
1388	16	9	47	f
1389	16	9	48	f
1390	16	9	49	f
1391	16	9	50	f
1392	16	9	51	f
1393	16	9	52	f
1394	16	9	53	f
1395	16	9	54	f
1396	16	9	55	f
1397	16	9	56	f
1398	16	9	57	f
1399	16	9	58	f
1400	16	9	59	f
1401	16	9	60	f
1402	16	9	61	f
1403	16	9	62	f
1404	16	9	63	f
1405	16	9	64	f
1406	16	9	65	f
1407	16	9	66	f
1408	16	10	1	f
1409	16	10	2	f
1410	16	10	3	f
1411	16	10	4	f
1412	16	10	5	f
1413	16	10	6	f
1414	16	10	7	f
1415	16	10	8	f
1416	16	10	9	f
1417	16	10	10	f
1418	16	10	11	f
1419	16	10	12	f
1420	16	10	13	f
1421	16	10	14	f
1422	16	10	15	f
1423	16	10	16	f
1424	16	10	17	f
1425	16	10	18	f
1426	16	10	19	f
1427	16	10	20	f
1428	16	10	21	f
1429	16	10	22	f
1430	16	10	23	f
1431	16	10	24	f
1432	16	10	25	f
1433	16	10	26	f
1434	16	10	27	f
1435	16	10	28	f
1436	16	10	29	f
1437	16	10	30	f
1438	16	10	31	f
1439	16	10	32	f
1440	16	10	33	f
1441	16	10	34	f
1442	16	10	35	f
1443	16	10	36	f
1444	16	10	37	f
1445	16	10	38	f
1446	16	10	39	f
1447	16	10	40	f
1448	16	10	41	f
1449	16	10	42	f
1450	16	10	43	f
1451	16	10	44	f
1452	16	10	45	f
1453	16	10	46	f
1454	16	10	47	f
1455	16	10	48	f
1456	16	10	49	f
1457	16	10	50	f
1458	16	10	51	f
1459	16	10	52	f
1460	16	10	53	f
1461	16	10	54	f
1462	16	10	55	f
1463	16	10	56	f
1464	16	10	57	f
1465	16	10	58	f
1466	16	10	59	f
1467	16	10	60	f
1468	16	10	61	f
1469	16	10	62	f
1470	16	10	63	f
1471	16	10	64	f
1472	16	10	65	f
1473	16	10	66	f
1474	16	11	1	f
1475	16	11	2	f
1476	16	11	3	f
1477	16	11	4	f
1478	16	11	5	f
1479	16	11	6	f
1480	16	11	7	f
1481	16	11	8	f
1482	16	11	9	f
1483	16	11	10	f
1484	16	11	11	f
1485	16	11	12	f
1486	16	11	13	f
1487	16	11	14	f
1488	16	11	15	f
1489	16	11	16	f
1490	16	11	17	f
1491	16	11	18	f
1492	16	11	19	f
1493	16	11	20	f
1494	16	11	21	f
1495	16	11	22	f
1496	16	11	23	f
1497	16	11	24	f
1498	16	11	25	f
1499	16	11	26	f
1500	16	11	27	f
1501	16	11	28	f
1502	16	11	29	f
1503	16	11	30	f
1504	16	11	31	f
1505	16	11	32	f
1506	16	11	33	f
1507	16	11	34	f
1508	16	11	35	f
1509	16	11	36	f
1510	16	11	37	f
1511	16	11	38	f
1512	16	11	39	f
1513	16	11	40	f
1514	16	11	41	f
1515	16	11	42	f
1516	16	11	43	f
1517	16	11	44	f
1518	16	11	45	f
1519	16	11	46	f
1520	16	11	47	f
1521	16	11	48	f
1522	16	11	49	f
1523	16	11	50	f
1524	16	11	51	f
1525	16	11	52	f
1526	16	11	53	f
1527	16	11	54	f
1528	16	11	55	f
1529	16	11	56	f
1530	16	11	57	f
1531	16	11	58	f
1532	16	11	59	f
1533	16	11	60	f
1534	16	11	61	f
1535	16	11	62	f
1536	16	11	63	f
1537	16	11	64	f
1538	16	11	65	f
1539	16	11	66	f
1541	17	12	2	f
1542	17	12	3	f
1543	17	12	4	f
1544	17	12	5	f
1545	17	12	6	f
1546	17	12	7	f
1547	17	12	8	f
1548	17	12	9	f
1549	17	12	10	f
1550	17	12	11	f
1551	17	12	12	f
1552	17	12	13	f
1553	17	12	14	f
1554	17	12	15	f
1555	17	12	16	f
1556	17	12	17	f
1557	17	12	18	f
1558	17	13	1	f
1559	17	13	2	f
1560	17	13	3	f
1561	17	13	4	f
1562	17	13	5	f
1563	17	13	6	f
1564	17	13	7	f
1565	17	13	8	f
1566	17	13	9	f
1567	17	13	10	f
1568	17	13	11	f
1569	17	13	12	f
1570	17	13	13	f
1571	17	13	14	f
1572	17	13	15	f
1573	17	13	16	f
1574	17	13	17	f
1575	17	13	18	f
1576	17	13	19	f
1577	17	13	20	f
1578	17	13	21	f
1579	17	13	22	f
1580	17	13	23	f
1581	17	13	24	f
1582	17	13	25	f
1583	17	13	26	f
1584	17	13	27	f
1585	17	13	28	f
1586	17	13	29	f
1587	17	13	30	f
1588	17	13	31	f
1589	17	13	32	f
1590	17	13	33	f
1591	17	13	34	f
1592	17	13	35	f
1593	17	13	36	f
1594	17	14	1	f
1595	17	14	2	f
1596	17	14	3	f
1597	17	14	4	f
1598	17	14	5	f
1599	17	14	6	f
1600	17	14	7	f
1601	17	14	8	f
1602	17	14	9	f
1603	17	14	10	f
1604	17	14	11	f
1605	17	14	12	f
1606	17	14	13	f
1607	17	14	14	f
1608	17	14	15	f
1609	17	14	16	f
1610	17	14	17	f
1611	17	14	18	f
1612	17	14	19	f
1613	17	14	20	f
1614	17	14	21	f
1615	17	14	22	f
1616	17	14	23	f
1617	17	14	24	f
1618	17	14	25	f
1619	17	14	26	f
1620	17	14	27	f
1621	17	14	28	f
1622	17	14	29	f
1623	17	14	30	f
1624	17	14	31	f
1625	17	14	32	f
1626	17	14	33	f
1627	17	14	34	f
1628	17	14	35	f
1629	17	14	36	f
1630	17	15	1	f
1631	17	15	2	f
1632	17	15	3	f
1633	17	15	4	f
1634	17	15	5	f
1635	17	15	6	f
1636	17	15	7	f
1637	17	15	8	f
1638	17	15	9	f
1639	17	15	10	f
1640	17	15	11	f
1641	17	15	12	f
1642	17	15	13	f
1643	17	15	14	f
1644	17	15	15	f
1645	17	15	16	f
1646	17	15	17	f
1647	17	15	18	f
1648	17	15	19	f
1649	17	15	20	f
1650	17	15	21	f
1651	17	15	22	f
1652	17	15	23	f
1653	17	15	24	f
1654	17	15	25	f
1655	17	15	26	f
1656	17	15	27	f
1657	17	15	28	f
1658	17	15	29	f
1659	17	15	30	f
1660	17	15	31	f
1661	17	15	32	f
1662	17	15	33	f
1663	17	15	34	f
1664	17	15	35	f
1665	17	15	36	f
1666	17	15	37	f
1667	17	15	38	f
1668	17	15	39	f
1669	17	15	40	f
1670	17	15	41	f
1671	17	15	42	f
1672	17	15	43	f
1673	17	15	44	f
1674	17	15	45	f
1675	17	15	46	f
1676	17	15	47	f
1677	17	15	48	f
1678	17	15	49	f
1679	17	15	50	f
1680	17	15	51	f
1681	17	15	52	f
1682	17	15	53	f
1683	17	15	54	f
1684	18	12	1	f
1685	18	12	2	f
1686	18	12	3	f
1687	18	12	4	f
1688	18	12	5	f
1689	18	12	6	f
1690	18	12	7	f
1691	18	12	8	f
1692	18	12	9	f
1693	18	12	10	f
1694	18	12	11	f
1695	18	12	12	f
1696	18	12	13	f
1697	18	12	14	f
1698	18	12	15	f
1699	18	12	16	f
1700	18	12	17	f
1701	18	12	18	f
1702	18	13	1	f
1703	18	13	2	f
1704	18	13	3	f
1705	18	13	4	f
1706	18	13	5	f
1707	18	13	6	f
1708	18	13	7	f
1709	18	13	8	f
1710	18	13	9	f
1711	18	13	10	f
1712	18	13	11	f
1713	18	13	12	f
1714	18	13	13	f
1715	18	13	14	f
1716	18	13	15	f
1717	18	13	16	f
1718	18	13	17	f
1719	18	13	18	f
1720	18	13	19	f
1721	18	13	20	f
1722	18	13	21	f
1723	18	13	22	f
1724	18	13	23	f
1725	18	13	24	f
1726	18	13	25	f
1727	18	13	26	f
1728	18	13	27	f
1729	18	13	28	f
1730	18	13	29	f
1731	18	13	30	f
1732	18	13	31	f
1733	18	13	32	f
1734	18	13	33	f
1735	18	13	34	f
1736	18	13	35	f
1737	18	13	36	f
1738	18	14	1	f
1739	18	14	2	f
1740	18	14	3	f
1741	18	14	4	f
1742	18	14	5	f
1743	18	14	6	f
1744	18	14	7	f
1745	18	14	8	f
1746	18	14	9	f
1747	18	14	10	f
1748	18	14	11	f
1749	18	14	12	f
1750	18	14	13	f
1751	18	14	14	f
1752	18	14	15	f
1753	18	14	16	f
1754	18	14	17	f
1755	18	14	18	f
1756	18	14	19	f
1757	18	14	20	f
1758	18	14	21	f
1759	18	14	22	f
1760	18	14	23	f
1761	18	14	24	f
1762	18	14	25	f
1763	18	14	26	f
1764	18	14	27	f
1765	18	14	28	f
1766	18	14	29	f
1767	18	14	30	f
1768	18	14	31	f
1769	18	14	32	f
1770	18	14	33	f
1771	18	14	34	f
1772	18	14	35	f
1773	18	14	36	f
1774	18	15	1	f
1775	18	15	2	f
1776	18	15	3	f
1777	18	15	4	f
1778	18	15	5	f
1779	18	15	6	f
1780	18	15	7	f
1781	18	15	8	f
1782	18	15	9	f
1783	18	15	10	f
1784	18	15	11	f
1785	18	15	12	f
1786	18	15	13	f
1787	18	15	14	f
1788	18	15	15	f
1789	18	15	16	f
1790	18	15	17	f
1791	18	15	18	f
1792	18	15	19	f
1793	18	15	20	f
1794	18	15	21	f
1795	18	15	22	f
1796	18	15	23	f
1797	18	15	24	f
1798	18	15	25	f
1799	18	15	26	f
1800	18	15	27	f
1801	18	15	28	f
1802	18	15	29	f
1803	18	15	30	f
1804	18	15	31	f
1805	18	15	32	f
1806	18	15	33	f
1807	18	15	34	f
1808	18	15	35	f
1809	18	15	36	f
1810	18	15	37	f
1811	18	15	38	f
1812	18	15	39	f
1813	18	15	40	f
1814	18	15	41	f
1815	18	15	42	f
1816	18	15	43	f
1817	18	15	44	f
1818	18	15	45	f
1819	18	15	46	f
1820	18	15	47	f
1821	18	15	48	f
1822	18	15	49	f
1823	18	15	50	f
1824	18	15	51	f
1825	18	15	52	f
1826	18	15	53	f
1827	18	15	54	f
1829	19	16	2	f
1830	19	16	3	f
1831	19	16	4	f
1832	19	16	5	f
1833	19	16	6	f
1834	19	16	7	f
1835	19	16	8	f
1836	19	16	9	f
1837	19	16	10	f
1838	19	16	11	f
1839	19	16	12	f
1840	19	16	13	f
1841	19	16	14	f
1842	19	16	15	f
1843	19	16	16	f
1844	19	16	17	f
1845	19	16	18	f
1846	19	17	1	f
1847	19	17	2	f
1848	19	17	3	f
1849	19	17	4	f
1850	19	17	5	f
1851	19	17	6	f
1852	19	17	7	f
1853	19	17	8	f
1854	19	17	9	f
1855	19	17	10	f
1856	19	17	11	f
1857	19	17	12	f
1858	19	17	13	f
1859	19	17	14	f
1860	19	17	15	f
1861	19	17	16	f
1862	19	17	17	f
1863	19	17	18	f
1864	19	17	19	f
1865	19	17	20	f
1866	19	17	21	f
1867	19	17	22	f
1868	19	17	23	f
1869	19	17	24	f
1870	19	17	25	f
1871	19	17	26	f
1872	19	17	27	f
1873	19	17	28	f
1874	19	17	29	f
1875	19	17	30	f
1876	19	17	31	f
1877	19	17	32	f
1878	19	17	33	f
1879	19	17	34	f
1880	19	17	35	f
1881	19	17	36	f
1882	19	18	1	f
1883	19	18	2	f
1884	19	18	3	f
1885	19	18	4	f
1886	19	18	5	f
1887	19	18	6	f
1888	19	18	7	f
1889	19	18	8	f
1890	19	18	9	f
1891	19	18	10	f
1892	19	18	11	f
1893	19	18	12	f
1894	19	18	13	f
1895	19	18	14	f
1896	19	18	15	f
1897	19	18	16	f
1898	19	18	17	f
1899	19	18	18	f
1900	19	18	19	f
1901	19	18	20	f
1902	19	18	21	f
1903	19	18	22	f
1904	19	18	23	f
1905	19	18	24	f
1906	19	18	25	f
1907	19	18	26	f
1908	19	18	27	f
1909	19	18	28	f
1910	19	18	29	f
1911	19	18	30	f
1912	19	18	31	f
1913	19	18	32	f
1914	19	18	33	f
1915	19	18	34	f
1916	19	18	35	f
1917	19	18	36	f
1918	19	19	1	f
1919	19	19	2	f
1920	19	19	3	f
1921	19	19	4	f
1922	19	19	5	f
1923	19	19	6	f
1924	19	19	7	f
1925	19	19	8	f
1926	19	19	9	f
1927	19	19	10	f
1928	19	19	11	f
1929	19	19	12	f
1930	19	19	13	f
1931	19	19	14	f
1932	19	19	15	f
1933	19	19	16	f
1934	19	19	17	f
1935	19	19	18	f
1936	19	19	19	f
1937	19	19	20	f
1938	19	19	21	f
1939	19	19	22	f
1940	19	19	23	f
1941	19	19	24	f
1942	19	19	25	f
1943	19	19	26	f
1944	19	19	27	f
1945	19	19	28	f
1946	19	19	29	f
1947	19	19	30	f
1948	19	19	31	f
1949	19	19	32	f
1950	19	19	33	f
1951	19	19	34	f
1952	19	19	35	f
1953	19	19	36	f
1954	19	19	37	f
1955	19	19	38	f
1956	19	19	39	f
1957	19	19	40	f
1958	19	19	41	f
1959	19	19	42	f
1960	19	19	43	f
1961	19	19	44	f
1962	19	19	45	f
1963	19	19	46	f
1964	19	19	47	f
1965	19	19	48	f
1966	19	19	49	f
1967	19	19	50	f
1968	19	19	51	f
1969	19	19	52	f
1970	19	19	53	f
1971	19	19	54	f
1973	20	16	2	f
1974	20	16	3	f
1975	20	16	4	f
1976	20	16	5	f
1977	20	16	6	f
1978	20	16	7	f
1979	20	16	8	f
1980	20	16	9	f
1981	20	16	10	f
1982	20	16	11	f
1983	20	16	12	f
1984	20	16	13	f
1985	20	16	14	f
1986	20	16	15	f
1987	20	16	16	f
1988	20	16	17	f
1989	20	16	18	f
1990	20	17	1	f
1991	20	17	2	f
1992	20	17	3	f
1993	20	17	4	f
1994	20	17	5	f
1995	20	17	6	f
1996	20	17	7	f
1997	20	17	8	f
1998	20	17	9	f
1999	20	17	10	f
2000	20	17	11	f
2001	20	17	12	f
2002	20	17	13	f
2003	20	17	14	f
2004	20	17	15	f
2005	20	17	16	f
2006	20	17	17	f
2007	20	17	18	f
2008	20	17	19	f
2009	20	17	20	f
2010	20	17	21	f
2011	20	17	22	f
2012	20	17	23	f
2013	20	17	24	f
2014	20	17	25	f
2015	20	17	26	f
2016	20	17	27	f
2017	20	17	28	f
2018	20	17	29	f
2019	20	17	30	f
2020	20	17	31	f
2021	20	17	32	f
2022	20	17	33	f
2023	20	17	34	f
2024	20	17	35	f
2025	20	17	36	f
2026	20	18	1	f
2027	20	18	2	f
2028	20	18	3	f
2029	20	18	4	f
2030	20	18	5	f
2031	20	18	6	f
2032	20	18	7	f
2033	20	18	8	f
2034	20	18	9	f
2035	20	18	10	f
2036	20	18	11	f
2037	20	18	12	f
2038	20	18	13	f
2039	20	18	14	f
2040	20	18	15	f
2041	20	18	16	f
2042	20	18	17	f
2043	20	18	18	f
2044	20	18	19	f
2045	20	18	20	f
2046	20	18	21	f
2047	20	18	22	f
2048	20	18	23	f
2049	20	18	24	f
2050	20	18	25	f
2051	20	18	26	f
2052	20	18	27	f
2053	20	18	28	f
2054	20	18	29	f
2055	20	18	30	f
2056	20	18	31	f
2057	20	18	32	f
2058	20	18	33	f
2059	20	18	34	f
2060	20	18	35	f
2061	20	18	36	f
2062	20	19	1	f
2063	20	19	2	f
2064	20	19	3	f
2065	20	19	4	f
2066	20	19	5	f
2067	20	19	6	f
2068	20	19	7	f
2069	20	19	8	f
2070	20	19	9	f
2071	20	19	10	f
2072	20	19	11	f
2073	20	19	12	f
2074	20	19	13	f
2075	20	19	14	f
2076	20	19	15	f
2077	20	19	16	f
2078	20	19	17	f
2079	20	19	18	f
2080	20	19	19	f
2081	20	19	20	f
2082	20	19	21	f
2083	20	19	22	f
2084	20	19	23	f
2085	20	19	24	f
2086	20	19	25	f
2087	20	19	26	f
2088	20	19	27	f
2089	20	19	28	f
2090	20	19	29	f
2091	20	19	30	f
2092	20	19	31	f
2093	20	19	32	f
2094	20	19	33	f
2095	20	19	34	f
2096	20	19	35	f
2097	20	19	36	f
2098	20	19	37	f
2099	20	19	38	f
2100	20	19	39	f
2101	20	19	40	f
2102	20	19	41	f
2103	20	19	42	f
2104	20	19	43	f
2105	20	19	44	f
2106	20	19	45	f
2107	20	19	46	f
2108	20	19	47	f
2109	20	19	48	f
2110	20	19	49	f
2111	20	19	50	f
2112	20	19	51	f
2113	20	19	52	f
2114	20	19	53	f
2115	20	19	54	f
2117	21	20	2	f
2118	21	20	3	f
2119	21	20	4	f
2120	21	20	5	f
2121	21	20	6	f
2122	21	20	7	f
2123	21	20	8	f
2124	21	20	9	f
2125	21	20	10	f
2126	21	20	11	f
2127	21	20	12	f
2128	21	20	13	f
2129	21	20	14	f
2130	21	20	15	f
2131	21	20	16	f
2132	21	20	17	f
2133	21	20	18	f
2134	21	20	19	f
2135	21	20	20	f
2136	21	20	21	f
2137	21	20	22	f
2138	21	20	23	f
2139	21	20	24	f
2140	21	20	25	f
2141	21	20	26	f
2142	21	20	27	f
2143	21	20	28	f
2144	21	20	29	f
2145	21	20	30	f
2146	21	20	31	f
2147	21	20	32	f
2148	21	20	33	f
2149	21	20	34	f
2150	21	20	35	f
2151	21	20	36	f
2152	21	21	1	f
2153	21	21	2	f
2154	21	21	3	f
2155	21	21	4	f
2156	21	21	5	f
2157	21	21	6	f
2158	21	21	7	f
2159	21	21	8	f
2160	21	21	9	f
2161	21	21	10	f
2162	21	21	11	f
2163	21	21	12	f
2164	21	21	13	f
2165	21	21	14	f
2166	21	21	15	f
2167	21	21	16	f
2168	21	21	17	f
2169	21	21	18	f
2170	21	21	19	f
2171	21	21	20	f
2172	21	21	21	f
2173	21	21	22	f
2174	21	21	23	f
2175	21	21	24	f
2176	21	21	25	f
2177	21	21	26	f
2178	21	21	27	f
2179	21	21	28	f
2180	21	21	29	f
2181	21	21	30	f
2182	21	21	31	f
2183	21	21	32	f
2184	21	21	33	f
2185	21	21	34	f
2186	21	21	35	f
2187	21	21	36	f
2188	21	22	1	f
2189	21	22	2	f
2190	21	22	3	f
2191	21	22	4	f
2192	21	22	5	f
2193	21	22	6	f
2194	21	22	7	f
2195	21	22	8	f
2196	21	22	9	f
2197	21	22	10	f
2198	21	22	11	f
2199	21	22	12	f
2200	21	22	13	f
2201	21	22	14	f
2202	21	22	15	f
2203	21	22	16	f
2204	21	22	17	f
2205	21	22	18	f
2206	21	22	19	f
2207	21	22	20	f
2208	21	22	21	f
2209	21	22	22	f
2210	21	22	23	f
2211	21	22	24	f
2212	21	22	25	f
2213	21	22	26	f
2214	21	22	27	f
2215	21	22	28	f
2216	21	22	29	f
2217	21	22	30	f
2218	21	22	31	f
2219	21	22	32	f
2220	21	22	33	f
2221	21	22	34	f
2222	21	22	35	f
2223	21	22	36	f
2224	21	22	37	f
2225	21	22	38	f
2226	21	22	39	f
2227	21	22	40	f
2228	21	22	41	f
2229	21	22	42	f
2230	21	22	43	f
2231	21	22	44	f
2232	21	22	45	f
2233	21	22	46	f
2234	21	22	47	f
2235	21	22	48	f
2236	21	22	49	f
2237	21	22	50	f
2238	21	22	51	f
2239	21	22	52	f
2240	21	22	53	f
2241	21	22	54	f
2242	21	23	1	f
2243	21	23	2	f
2244	21	23	3	f
2245	21	23	4	f
2246	21	23	5	f
2247	21	23	6	f
2248	21	23	7	f
2249	21	23	8	f
2250	21	23	9	f
2251	21	23	10	f
2252	21	23	11	f
2253	21	23	12	f
2254	21	23	13	f
2255	21	23	14	f
2256	21	23	15	f
2257	21	23	16	f
2258	21	23	17	f
2259	21	23	18	f
2260	21	23	19	f
2261	21	23	20	f
2262	21	23	21	f
2263	21	23	22	f
2264	21	23	23	f
2265	21	23	24	f
2266	21	23	25	f
2267	21	23	26	f
2268	21	23	27	f
2269	21	23	28	f
2270	21	23	29	f
2271	21	23	30	f
2272	21	23	31	f
2273	21	23	32	f
2274	21	23	33	f
2275	21	23	34	f
2276	21	23	35	f
2277	21	23	36	f
2278	21	23	37	f
2279	21	23	38	f
2280	21	23	39	f
2281	21	23	40	f
2282	21	23	41	f
2283	21	23	42	f
2284	21	23	43	f
2285	21	23	44	f
2286	21	23	45	f
2287	21	23	46	f
2288	21	23	47	f
2289	21	23	48	f
2290	21	23	49	f
2291	21	23	50	f
2292	21	23	51	f
2293	21	23	52	f
2294	21	23	53	f
2295	21	23	54	f
2297	22	20	2	f
2298	22	20	3	f
2299	22	20	4	f
2300	22	20	5	f
2301	22	20	6	f
2302	22	20	7	f
2303	22	20	8	f
2304	22	20	9	f
2305	22	20	10	f
2306	22	20	11	f
2307	22	20	12	f
2308	22	20	13	f
2309	22	20	14	f
2310	22	20	15	f
2311	22	20	16	f
2312	22	20	17	f
2313	22	20	18	f
2314	22	20	19	f
2315	22	20	20	f
2316	22	20	21	f
2317	22	20	22	f
2318	22	20	23	f
2319	22	20	24	f
2320	22	20	25	f
2321	22	20	26	f
2322	22	20	27	f
2323	22	20	28	f
2324	22	20	29	f
2325	22	20	30	f
2326	22	20	31	f
2327	22	20	32	f
2328	22	20	33	f
2329	22	20	34	f
2330	22	20	35	f
2331	22	20	36	f
2332	22	21	1	f
2333	22	21	2	f
2334	22	21	3	f
2335	22	21	4	f
2336	22	21	5	f
2337	22	21	6	f
2338	22	21	7	f
2339	22	21	8	f
2340	22	21	9	f
2341	22	21	10	f
2342	22	21	11	f
2343	22	21	12	f
2344	22	21	13	f
2345	22	21	14	f
2346	22	21	15	f
2347	22	21	16	f
2348	22	21	17	f
2349	22	21	18	f
2350	22	21	19	f
2351	22	21	20	f
2352	22	21	21	f
2353	22	21	22	f
2354	22	21	23	f
2355	22	21	24	f
2356	22	21	25	f
2357	22	21	26	f
2358	22	21	27	f
2359	22	21	28	f
2360	22	21	29	f
2361	22	21	30	f
2362	22	21	31	f
2363	22	21	32	f
2364	22	21	33	f
2365	22	21	34	f
2366	22	21	35	f
2367	22	21	36	f
2368	22	22	1	f
2369	22	22	2	f
2370	22	22	3	f
2371	22	22	4	f
2372	22	22	5	f
2373	22	22	6	f
2374	22	22	7	f
2375	22	22	8	f
2376	22	22	9	f
2377	22	22	10	f
2378	22	22	11	f
2379	22	22	12	f
2380	22	22	13	f
2381	22	22	14	f
2382	22	22	15	f
2383	22	22	16	f
2384	22	22	17	f
2385	22	22	18	f
2386	22	22	19	f
2387	22	22	20	f
2388	22	22	21	f
2389	22	22	22	f
2390	22	22	23	f
2391	22	22	24	f
2392	22	22	25	f
2393	22	22	26	f
2394	22	22	27	f
2395	22	22	28	f
2396	22	22	29	f
2397	22	22	30	f
2398	22	22	31	f
2399	22	22	32	f
2400	22	22	33	f
2401	22	22	34	f
2402	22	22	35	f
2403	22	22	36	f
2404	22	22	37	f
2405	22	22	38	f
2406	22	22	39	f
2407	22	22	40	f
2408	22	22	41	f
2409	22	22	42	f
2410	22	22	43	f
2411	22	22	44	f
2412	22	22	45	f
2413	22	22	46	f
2414	22	22	47	f
2415	22	22	48	f
2416	22	22	49	f
2417	22	22	50	f
2418	22	22	51	f
2419	22	22	52	f
2420	22	22	53	f
2421	22	22	54	f
2422	22	23	1	f
2423	22	23	2	f
2424	22	23	3	f
2425	22	23	4	f
2426	22	23	5	f
2427	22	23	6	f
2428	22	23	7	f
2429	22	23	8	f
2430	22	23	9	f
2431	22	23	10	f
2432	22	23	11	f
2433	22	23	12	f
2434	22	23	13	f
2435	22	23	14	f
2436	22	23	15	f
2437	22	23	16	f
2438	22	23	17	f
2439	22	23	18	f
2440	22	23	19	f
2441	22	23	20	f
2442	22	23	21	f
2443	22	23	22	f
2444	22	23	23	f
2445	22	23	24	f
2446	22	23	25	f
2447	22	23	26	f
2448	22	23	27	f
2449	22	23	28	f
2450	22	23	29	f
2451	22	23	30	f
2452	22	23	31	f
2453	22	23	32	f
2454	22	23	33	f
2455	22	23	34	f
2456	22	23	35	f
2457	22	23	36	f
2458	22	23	37	f
2459	22	23	38	f
2460	22	23	39	f
2461	22	23	40	f
2462	22	23	41	f
2463	22	23	42	f
2464	22	23	43	f
2465	22	23	44	f
2466	22	23	45	f
2467	22	23	46	f
2468	22	23	47	f
2469	22	23	48	f
2470	22	23	49	f
2471	22	23	50	f
2472	22	23	51	f
2473	22	23	52	f
2474	22	23	53	f
2475	22	23	54	f
2477	23	24	2	f
2478	23	24	3	f
2479	23	24	4	f
2480	23	24	5	f
2481	23	24	6	f
2482	23	24	7	f
2483	23	24	8	f
2484	23	24	9	f
2485	23	24	10	f
2486	23	24	11	f
2487	23	24	12	f
2488	23	24	13	f
2489	23	24	14	f
2490	23	24	15	f
2491	23	24	16	f
2492	23	24	17	f
2493	23	24	18	f
2494	23	24	19	f
2495	23	24	20	f
2496	23	24	21	f
2497	23	24	22	f
2498	23	24	23	f
2499	23	24	24	f
2500	23	24	25	f
2501	23	24	26	f
2502	23	24	27	f
2503	23	24	28	f
2504	23	24	29	f
2505	23	24	30	f
2506	23	24	31	f
2507	23	24	32	f
2508	23	24	33	f
2509	23	24	34	f
2510	23	24	35	f
2511	23	24	36	f
2512	23	25	1	f
2513	23	25	2	f
2514	23	25	3	f
2515	23	25	4	f
2516	23	25	5	f
2517	23	25	6	f
2518	23	25	7	f
2519	23	25	8	f
2520	23	25	9	f
2521	23	25	10	f
2522	23	25	11	f
2523	23	25	12	f
2524	23	25	13	f
2525	23	25	14	f
2526	23	25	15	f
2527	23	25	16	f
2528	23	25	17	f
2529	23	25	18	f
2530	23	25	19	f
2531	23	25	20	f
2532	23	25	21	f
2533	23	25	22	f
2534	23	25	23	f
2535	23	25	24	f
2536	23	25	25	f
2537	23	25	26	f
2538	23	25	27	f
2539	23	25	28	f
2540	23	25	29	f
2541	23	25	30	f
2542	23	25	31	f
2543	23	25	32	f
2544	23	25	33	f
2545	23	25	34	f
2546	23	25	35	f
2547	23	25	36	f
2548	23	25	37	f
2549	23	25	38	f
2550	23	25	39	f
2551	23	25	40	f
2552	23	25	41	f
2553	23	25	42	f
2554	23	25	43	f
2555	23	25	44	f
2556	23	25	45	f
2557	23	25	46	f
2558	23	25	47	f
2559	23	25	48	f
2560	23	25	49	f
2561	23	25	50	f
2562	23	25	51	f
2563	23	25	52	f
2564	23	25	53	f
2565	23	25	54	f
2566	23	26	1	f
2567	23	26	2	f
2568	23	26	3	f
2569	23	26	4	f
2570	23	26	5	f
2571	23	26	6	f
2572	23	26	7	f
2573	23	26	8	f
2574	23	26	9	f
2575	23	26	10	f
2576	23	26	11	f
2577	23	26	12	f
2578	23	26	13	f
2579	23	26	14	f
2580	23	26	15	f
2581	23	26	16	f
2582	23	26	17	f
2583	23	26	18	f
2584	23	26	19	f
2585	23	26	20	f
2586	23	26	21	f
2587	23	26	22	f
2588	23	26	23	f
2589	23	26	24	f
2590	23	26	25	f
2591	23	26	26	f
2592	23	26	27	f
2593	23	26	28	f
2594	23	26	29	f
2595	23	26	30	f
2596	23	26	31	f
2597	23	26	32	f
2598	23	26	33	f
2599	23	26	34	f
2600	23	26	35	f
2601	23	26	36	f
2602	23	26	37	f
2603	23	26	38	f
2604	23	26	39	f
2605	23	26	40	f
2606	23	26	41	f
2607	23	26	42	f
2608	23	26	43	f
2609	23	26	44	f
2610	23	26	45	f
2611	23	26	46	f
2612	23	26	47	f
2613	23	26	48	f
2614	23	26	49	f
2615	23	26	50	f
2616	23	26	51	f
2617	23	26	52	f
2618	23	26	53	f
2619	23	26	54	f
2620	23	27	1	f
2621	23	27	2	f
2622	23	27	3	f
2623	23	27	4	f
2624	23	27	5	f
2625	23	27	6	f
2626	23	27	7	f
2627	23	27	8	f
2628	23	27	9	f
2629	23	27	10	f
2630	23	27	11	f
2631	23	27	12	f
2632	23	27	13	f
2633	23	27	14	f
2634	23	27	15	f
2635	23	27	16	f
2636	23	27	17	f
2637	23	27	18	f
2638	23	27	19	f
2639	23	27	20	f
2640	23	27	21	f
2641	23	27	22	f
2642	23	27	23	f
2643	23	27	24	f
2644	23	27	25	f
2645	23	27	26	f
2646	23	27	27	f
2647	23	27	28	f
2648	23	27	29	f
2649	23	27	30	f
2650	23	27	31	f
2651	23	27	32	f
2652	23	27	33	f
2653	23	27	34	f
2654	23	27	35	f
2655	23	27	36	f
2656	23	27	37	f
2657	23	27	38	f
2658	23	27	39	f
2659	23	27	40	f
2660	23	27	41	f
2661	23	27	42	f
2662	23	27	43	f
2663	23	27	44	f
2664	23	27	45	f
2665	23	27	46	f
2666	23	27	47	f
2667	23	27	48	f
2668	23	27	49	f
2669	23	27	50	f
2670	23	27	51	f
2671	23	27	52	f
2672	23	27	53	f
2673	23	27	54	f
2675	24	28	2	f
2676	24	28	3	f
2677	24	28	4	f
2678	24	28	5	f
2679	24	28	6	f
2680	24	28	7	f
2681	24	28	8	f
2682	24	28	9	f
2683	24	28	10	f
2684	24	28	11	f
2685	24	28	12	f
2686	24	28	13	f
2687	24	28	14	f
2688	24	28	15	f
2689	24	28	16	f
2690	24	28	17	f
2691	24	28	18	f
2692	24	28	19	f
2693	24	28	20	f
2694	24	28	21	f
2695	24	28	22	f
2696	24	28	23	f
2697	24	28	24	f
2698	24	28	25	f
2699	24	28	26	f
2700	24	28	27	f
2701	24	28	28	f
2702	24	28	29	f
2703	24	28	30	f
2704	24	28	31	f
2705	24	28	32	f
2706	24	28	33	f
2707	24	28	34	f
2708	24	28	35	f
2709	24	28	36	f
2710	24	28	37	f
2711	24	28	38	f
2712	24	28	39	f
2713	24	28	40	f
2714	24	28	41	f
2715	24	28	42	f
2716	24	28	43	f
2717	24	28	44	f
2718	24	28	45	f
2719	24	28	46	f
2720	24	28	47	f
2721	24	28	48	f
2722	24	28	49	f
2723	24	28	50	f
2724	24	28	51	f
2725	24	28	52	f
2726	24	28	53	f
2727	24	28	54	f
2728	24	28	55	f
2729	24	28	56	f
2730	24	28	57	f
2731	24	28	58	f
2732	24	28	59	f
2733	24	28	60	f
2734	24	29	1	f
2735	24	29	2	f
2736	24	29	3	f
2737	24	29	4	f
2738	24	29	5	f
2739	24	29	6	f
2740	24	29	7	f
2741	24	29	8	f
2742	24	29	9	f
2743	24	29	10	f
2744	24	29	11	f
2745	24	29	12	f
2746	24	29	13	f
2747	24	29	14	f
2748	24	29	15	f
2749	24	29	16	f
2750	24	29	17	f
2751	24	29	18	f
2752	24	29	19	f
2753	24	29	20	f
2754	24	29	21	f
2755	24	29	22	f
2756	24	29	23	f
2757	24	29	24	f
2758	24	29	25	f
2759	24	29	26	f
2760	24	29	27	f
2761	24	29	28	f
2762	24	29	29	f
2763	24	29	30	f
2764	24	29	31	f
2765	24	29	32	f
2766	24	29	33	f
2767	24	29	34	f
2768	24	29	35	f
2769	24	29	36	f
2770	24	29	37	f
2771	24	29	38	f
2772	24	29	39	f
2773	24	29	40	f
2774	24	29	41	f
2775	24	29	42	f
2776	24	29	43	f
2777	24	29	44	f
2778	24	29	45	f
2779	24	29	46	f
2780	24	29	47	f
2781	24	29	48	f
2782	24	29	49	f
2783	24	29	50	f
2784	24	29	51	f
2785	24	29	52	f
2786	24	29	53	f
2787	24	29	54	f
2788	24	29	55	f
2789	24	29	56	f
2790	24	29	57	f
2791	24	29	58	f
2792	24	29	59	f
2793	24	29	60	f
2794	24	30	1	f
2795	24	30	2	f
2796	24	30	3	f
2797	24	30	4	f
2798	24	30	5	f
2799	24	30	6	f
2800	24	30	7	f
2801	24	30	8	f
2802	24	30	9	f
2803	24	30	10	f
2804	24	30	11	f
2805	24	30	12	f
2806	24	30	13	f
2807	24	30	14	f
2808	24	30	15	f
2809	24	30	16	f
2810	24	30	17	f
2811	24	30	18	f
2812	24	30	19	f
2813	24	30	20	f
2814	24	30	21	f
2815	24	30	22	f
2816	24	30	23	f
2817	24	30	24	f
2818	24	30	25	f
2819	24	30	26	f
2820	24	30	27	f
2821	24	30	28	f
2822	24	30	29	f
2823	24	30	30	f
2824	24	30	31	f
2825	24	30	32	f
2826	24	30	33	f
2827	24	30	34	f
2828	24	30	35	f
2829	24	30	36	f
2830	24	30	37	f
2831	24	30	38	f
2832	24	30	39	f
2833	24	30	40	f
2834	24	30	41	f
2835	24	30	42	f
2836	24	30	43	f
2837	24	30	44	f
2838	24	30	45	f
2839	24	30	46	f
2840	24	30	47	f
2841	24	30	48	f
2842	24	30	49	f
2843	24	30	50	f
2844	24	30	51	f
2845	24	30	52	f
2846	24	30	53	f
2847	24	30	54	f
2848	24	30	55	f
2849	24	30	56	f
2850	24	30	57	f
2851	24	30	58	f
2852	24	30	59	f
2853	24	30	60	f
2854	25	28	1	f
2855	25	28	2	f
2856	25	28	3	f
2857	25	28	4	f
2858	25	28	5	f
2859	25	28	6	f
2860	25	28	7	f
2861	25	28	8	f
2862	25	28	9	f
2863	25	28	10	f
2864	25	28	11	f
2865	25	28	12	f
2866	25	28	13	f
2867	25	28	14	f
2868	25	28	15	f
2869	25	28	16	f
2870	25	28	17	f
2871	25	28	18	f
2872	25	28	19	f
2873	25	28	20	f
2874	25	28	21	f
2875	25	28	22	f
2876	25	28	23	f
2877	25	28	24	f
2878	25	28	25	f
2879	25	28	26	f
2880	25	28	27	f
2881	25	28	28	f
2882	25	28	29	f
2883	25	28	30	f
2884	25	28	31	f
2885	25	28	32	f
2886	25	28	33	f
2887	25	28	34	f
2888	25	28	35	f
2889	25	28	36	f
2890	25	28	37	f
2891	25	28	38	f
2892	25	28	39	f
2893	25	28	40	f
2894	25	28	41	f
2895	25	28	42	f
2896	25	28	43	f
2897	25	28	44	f
2898	25	28	45	f
2899	25	28	46	f
2900	25	28	47	f
2901	25	28	48	f
2902	25	28	49	f
2903	25	28	50	f
2904	25	28	51	f
2905	25	28	52	f
2906	25	28	53	f
2907	25	28	54	f
2908	25	28	55	f
2909	25	28	56	f
2910	25	28	57	f
2911	25	28	58	f
2912	25	28	59	f
2913	25	28	60	f
2914	25	29	1	f
2915	25	29	2	f
2916	25	29	3	f
2917	25	29	4	f
2918	25	29	5	f
2919	25	29	6	f
2920	25	29	7	f
2921	25	29	8	f
2922	25	29	9	f
2923	25	29	10	f
2924	25	29	11	f
2925	25	29	12	f
2926	25	29	13	f
2927	25	29	14	f
2928	25	29	15	f
2929	25	29	16	f
2930	25	29	17	f
2931	25	29	18	f
2932	25	29	19	f
2933	25	29	20	f
2934	25	29	21	f
2935	25	29	22	f
2936	25	29	23	f
2937	25	29	24	f
2938	25	29	25	f
2939	25	29	26	f
2940	25	29	27	f
2941	25	29	28	f
2942	25	29	29	f
2943	25	29	30	f
2944	25	29	31	f
2945	25	29	32	f
2946	25	29	33	f
2947	25	29	34	f
2948	25	29	35	f
2949	25	29	36	f
2950	25	29	37	f
2951	25	29	38	f
2952	25	29	39	f
2953	25	29	40	f
2954	25	29	41	f
2955	25	29	42	f
2956	25	29	43	f
2957	25	29	44	f
2958	25	29	45	f
2959	25	29	46	f
2960	25	29	47	f
2961	25	29	48	f
2962	25	29	49	f
2963	25	29	50	f
2964	25	29	51	f
2965	25	29	52	f
2966	25	29	53	f
2967	25	29	54	f
2968	25	29	55	f
2969	25	29	56	f
2970	25	29	57	f
2971	25	29	58	f
2972	25	29	59	f
2973	25	29	60	f
2974	25	30	1	f
2975	25	30	2	f
2976	25	30	3	f
2977	25	30	4	f
2978	25	30	5	f
2979	25	30	6	f
2980	25	30	7	f
2981	25	30	8	f
2982	25	30	9	f
2983	25	30	10	f
2984	25	30	11	f
2985	25	30	12	f
2986	25	30	13	f
2987	25	30	14	f
2988	25	30	15	f
2989	25	30	16	f
2990	25	30	17	f
2991	25	30	18	f
2992	25	30	19	f
2993	25	30	20	f
2994	25	30	21	f
2995	25	30	22	f
2996	25	30	23	f
2997	25	30	24	f
2998	25	30	25	f
2999	25	30	26	f
3000	25	30	27	f
3001	25	30	28	f
3002	25	30	29	f
3003	25	30	30	f
3004	25	30	31	f
3005	25	30	32	f
3006	25	30	33	f
3007	25	30	34	f
3008	25	30	35	f
3009	25	30	36	f
3010	25	30	37	f
3011	25	30	38	f
3012	25	30	39	f
3013	25	30	40	f
3014	25	30	41	f
3015	25	30	42	f
3016	25	30	43	f
3017	25	30	44	f
3018	25	30	45	f
3019	25	30	46	f
3020	25	30	47	f
3021	25	30	48	f
3022	25	30	49	f
3023	25	30	50	f
3024	25	30	51	f
3025	25	30	52	f
3026	25	30	53	f
3027	25	30	54	f
3028	25	30	55	f
3029	25	30	56	f
3030	25	30	57	f
3031	25	30	58	f
3032	25	30	59	f
3033	25	30	60	f
1	1	1	1	t
2	1	1	2	t
3	1	1	3	t
4	1	1	4	t
5	1	1	5	t
6	1	1	6	t
121	4	1	1	t
166	6	3	1	t
196	7	1	1	t
241	8	3	1	t
271	9	1	1	t
316	10	1	1	t
361	11	1	1	t
406	12	4	1	t
604	13	4	1	t
802	14	8	1	t
1048	15	8	1	t
1294	16	8	1	t
1540	17	12	1	t
1828	19	16	1	t
1972	20	16	1	t
2116	21	20	1	t
2296	22	20	1	t
2476	23	24	1	t
2674	24	28	1	t
3034	26	1	1	f
3035	26	1	2	f
3036	26	1	3	f
3037	26	1	4	f
3038	26	1	5	f
3040	26	1	7	f
3041	26	1	8	f
3042	26	1	9	f
3043	26	1	10	f
3044	26	1	11	f
3045	26	1	12	f
3046	26	1	13	f
3047	26	1	14	f
3048	26	1	15	f
3049	26	1	16	f
3050	26	1	17	f
3051	26	1	18	f
3052	26	2	1	f
3053	26	2	2	f
3054	26	2	3	f
3055	26	2	4	f
3056	26	2	5	f
3057	26	2	6	f
3058	26	2	7	f
3059	26	2	8	f
3060	26	2	9	f
3061	26	2	10	f
3062	26	2	11	f
3063	26	2	12	f
3064	26	2	13	f
3065	26	2	14	f
3066	26	2	15	f
3067	26	2	16	f
3068	26	2	17	f
3069	26	2	18	f
3070	26	2	19	f
3071	26	2	20	f
3072	26	2	21	f
3073	26	2	22	f
3074	26	2	23	f
3075	26	2	24	f
3076	26	2	25	f
3077	26	2	26	f
3078	26	2	27	f
3039	26	1	6	f
\.


--
-- Data for Name: trips; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.trips (id, route_id, train_id, planned_departure, planned_arrival, actual_departure, actual_arrival, status) FROM stdin;
20	7	6	2026-12-24 14:40:00	2026-12-25 14:30:00	\N	\N	По расписанию
3	2	1	2026-12-29 22:12:00	2026-12-30 06:15:00	\N	\N	По расписанию
4	1	1	2026-12-11 22:55:00	2026-12-13 22:55:00	\N	\N	По расписанию
6	1	2	2026-12-04 14:08:00	2026-12-05 14:08:00	\N	\N	По расписанию
7	1	1	2026-12-27 14:29:00	2026-12-28 14:29:00	\N	\N	По расписанию
10	3	1	2027-01-18 17:10:00	2027-01-19 16:50:00	\N	\N	По расписанию
11	3	1	2027-01-21 17:10:00	2027-01-22 16:50:00	\N	\N	По расписанию
12	4	3	2027-01-19 13:20:00	2027-01-20 22:35:00	\N	\N	По расписанию
13	4	3	2027-01-23 13:20:00	2027-01-24 22:35:00	\N	\N	По расписанию
14	5	4	2027-01-18 09:30:00	2027-01-18 13:25:00	\N	\N	По расписанию
15	5	4	2027-01-19 15:40:00	2027-01-19 19:30:00	\N	\N	По расписанию
16	5	4	2027-01-20 19:30:00	2027-01-20 23:25:00	\N	\N	По расписанию
17	6	5	2027-01-19 20:50:00	2027-01-20 08:20:00	\N	\N	По расписанию
18	6	5	2027-01-22 20:50:00	2027-01-23 08:20:00	\N	\N	По расписанию
19	7	6	2027-01-20 14:40:00	2027-01-21 14:30:00	\N	\N	По расписанию
21	8	7	2027-01-19 18:15:00	2027-01-20 15:25:00	\N	\N	По расписанию
22	8	7	2027-01-22 18:15:00	2027-01-23 15:25:00	\N	\N	По расписанию
23	9	8	2027-01-20 21:00:00	2027-01-21 17:45:00	\N	\N	По расписанию
24	10	9	2027-01-18 16:35:00	2027-01-18 21:10:00	\N	\N	По расписанию
25	10	9	2027-01-19 16:35:00	2027-01-19 21:10:00	\N	\N	По расписанию
8	2	2	2026-12-27 15:23:00	2026-12-28 15:23:00	\N	\N	По расписанию
9	2	1	2026-12-27 15:57:00	2026-12-28 15:57:00	\N	\N	По расписанию
26	5	1	2026-12-26 13:21:00	2026-12-26 18:21:00	\N	\N	По расписанию
1	1	1	2027-01-05 18:40:00	2027-01-06 20:15:00	2026-12-25 11:16:47.951285	2026-12-25 11:16:50.132779	Прибыл
2	2	2	2027-01-06 08:15:00	2027-01-06 15:10:00	2026-12-25 11:16:58.611216	\N	Отправлен
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.users (id, login, password_hash, role, full_name) FROM stdin;
1	admin	scrypt:32768:8:1$DQE0xLQZM1dUO8qp$c51924df91e764708f01c3516540d2914a3aed546cc6173004ae5fca74dc8ed3f70c6e9aea4dcb6d3c65d7985ecdb19170945d00f18dc49a5d1eb412e5845090	admin	Смирнов А.В. (Администратор)
2	cashier	scrypt:32768:8:1$KHnYtXqfIsi4s5hC$49ec8d0d4c0db3f888c5f67f99604a66dcb98b1d3ede2f4a29feeb6307af4b28a1077362857e8dd5e36bb2f7d34815ab0d817f1ac397f74b7e59e90a5be8e1f6	cashier	Иванова Е.П. (Кассир)
3	disp	scrypt:32768:8:1$q3RNAPJNoPK2OL7k$64133269949603901097c0e01269a28b448faa894352a502b40e7367143316f134612bb8c93cd82fa3c5a23740d3ccbd5cb164e588a0b1de61f7659f00a658ed	dispatcher	Козлов Д.С. (Диспетчер)
6	pass	scrypt:32768:8:1$MQzgJ2RRRfyoy9XV$4b7c490b9b190f28569cd0f1a08babe5f00b27e71b1c06aa9c48d2cae3897b1d11235996b7072c60408b7d3dfee528a2aa47dc022ac51ff5fb8fb2132fef5e3d	passenger	Лимаренко С.А.
\.


--
-- Name: carriages_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.carriages_id_seq', 30, true);


--
-- Name: passengers_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.passengers_id_seq', 25, true);


--
-- Name: route_stops_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.route_stops_id_seq', 31, true);


--
-- Name: routes_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.routes_id_seq', 10, true);


--
-- Name: stations_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.stations_id_seq', 26, true);


--
-- Name: tickets_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.tickets_id_seq', 31, true);


--
-- Name: trains_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.trains_id_seq', 9, true);


--
-- Name: trip_seats_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.trip_seats_id_seq', 3078, true);


--
-- Name: trips_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.trips_id_seq', 26, true);


--
-- Name: users_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.users_id_seq', 6, true);


--
-- Name: alembic_version alembic_version_pkc; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.alembic_version
    ADD CONSTRAINT alembic_version_pkc PRIMARY KEY (version_num);


--
-- Name: carriages carriages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.carriages
    ADD CONSTRAINT carriages_pkey PRIMARY KEY (id);


--
-- Name: passengers passengers_doc_series_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passengers
    ADD CONSTRAINT passengers_doc_series_number_key UNIQUE (doc_series_number);


--
-- Name: passengers passengers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.passengers
    ADD CONSTRAINT passengers_pkey PRIMARY KEY (id);


--
-- Name: route_stops route_stops_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops
    ADD CONSTRAINT route_stops_pkey PRIMARY KEY (id);


--
-- Name: routes routes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routes
    ADD CONSTRAINT routes_pkey PRIMARY KEY (id);


--
-- Name: routes routes_route_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routes
    ADD CONSTRAINT routes_route_code_key UNIQUE (route_code);


--
-- Name: stations stations_esr_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations
    ADD CONSTRAINT stations_esr_code_key UNIQUE (esr_code);


--
-- Name: stations stations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.stations
    ADD CONSTRAINT stations_pkey PRIMARY KEY (id);


--
-- Name: tickets tickets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_pkey PRIMARY KEY (id);


--
-- Name: trains trains_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trains
    ADD CONSTRAINT trains_pkey PRIMARY KEY (id);


--
-- Name: trains trains_train_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trains
    ADD CONSTRAINT trains_train_number_key UNIQUE (train_number);


--
-- Name: trip_seats trip_seats_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trip_seats
    ADD CONSTRAINT trip_seats_pkey PRIMARY KEY (id);


--
-- Name: trips trips_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trips
    ADD CONSTRAINT trips_pkey PRIMARY KEY (id);


--
-- Name: route_stops uq_route_station; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops
    ADD CONSTRAINT uq_route_station UNIQUE (route_id, station_id);


--
-- Name: route_stops uq_route_stop_order; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops
    ADD CONSTRAINT uq_route_stop_order UNIQUE (route_id, stop_order);


--
-- Name: carriages uq_train_carriage_num; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.carriages
    ADD CONSTRAINT uq_train_carriage_num UNIQUE (train_id, carriage_number);


--
-- Name: trip_seats uq_trip_carriage_seat; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trip_seats
    ADD CONSTRAINT uq_trip_carriage_seat UNIQUE (trip_id, carriage_id, seat_number);


--
-- Name: users users_login_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_login_key UNIQUE (login);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: uq_tickets_active_trip_seat; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX uq_tickets_active_trip_seat ON public.tickets USING btree (trip_id, seat_id) WHERE ((status)::text <> 'cancelled'::text);


--
-- Name: trips trg_after_trip_insert; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_after_trip_insert AFTER INSERT ON public.trips FOR EACH ROW EXECUTE FUNCTION public.generate_trip_seats();


--
-- Name: tickets trg_ticket_seat_sync; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER trg_ticket_seat_sync BEFORE INSERT OR UPDATE ON public.tickets FOR EACH ROW EXECUTE FUNCTION public.sync_seat_occupancy();


--
-- Name: carriages carriages_train_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.carriages
    ADD CONSTRAINT carriages_train_id_fkey FOREIGN KEY (train_id) REFERENCES public.trains(id) ON DELETE CASCADE;


--
-- Name: route_stops route_stops_route_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops
    ADD CONSTRAINT route_stops_route_id_fkey FOREIGN KEY (route_id) REFERENCES public.routes(id) ON DELETE CASCADE;


--
-- Name: route_stops route_stops_station_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.route_stops
    ADD CONSTRAINT route_stops_station_id_fkey FOREIGN KEY (station_id) REFERENCES public.stations(id);


--
-- Name: tickets tickets_arrival_station_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_arrival_station_id_fkey FOREIGN KEY (arrival_station_id) REFERENCES public.stations(id);


--
-- Name: tickets tickets_cashier_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_cashier_id_fkey FOREIGN KEY (cashier_id) REFERENCES public.users(id);


--
-- Name: tickets tickets_departure_station_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_departure_station_id_fkey FOREIGN KEY (departure_station_id) REFERENCES public.stations(id);


--
-- Name: tickets tickets_passenger_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_passenger_id_fkey FOREIGN KEY (passenger_id) REFERENCES public.passengers(id);


--
-- Name: tickets tickets_seat_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_seat_id_fkey FOREIGN KEY (seat_id) REFERENCES public.trip_seats(id);


--
-- Name: tickets tickets_trip_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES public.trips(id);


--
-- Name: tickets tickets_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tickets
    ADD CONSTRAINT tickets_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: trip_seats trip_seats_carriage_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trip_seats
    ADD CONSTRAINT trip_seats_carriage_id_fkey FOREIGN KEY (carriage_id) REFERENCES public.carriages(id);


--
-- Name: trip_seats trip_seats_trip_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trip_seats
    ADD CONSTRAINT trip_seats_trip_id_fkey FOREIGN KEY (trip_id) REFERENCES public.trips(id) ON DELETE CASCADE;


--
-- Name: trips trips_route_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trips
    ADD CONSTRAINT trips_route_id_fkey FOREIGN KEY (route_id) REFERENCES public.routes(id);


--
-- Name: trips trips_train_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.trips
    ADD CONSTRAINT trips_train_id_fkey FOREIGN KEY (train_id) REFERENCES public.trains(id);


--
-- PostgreSQL database dump complete
--

\unrestrict 6FCgE5XFbw5SisMXJ7gVN4hlW2Cgw3qbrx5lwP3Dq72KqNhfKZ4obCVF0KJLKRr

