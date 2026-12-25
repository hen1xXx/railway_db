from datetime import datetime, timedelta
from decimal import Decimal
from app import create_app
from app.extensions import db
from app.models import Station, Route, RouteStop, Train, Carriage, Trip


def seed_data():
    # 1. Станции (18 крупных узловых и промежуточных станций РФ с реальными кодами ЕСР)
    stations_data = [
        ("191602", "Москва-Пассажирская-Казанская", "Москва", "Москва"),
        ("194102", "Москва-Пассажирская-Курская", "Москва", "Москва"),
        ("031807", "Санкт-Петербург-Главный", "Санкт-Петербург", "Санкт-Петербург"),
        ("260101", "Нижний Новгород-Московский", "Нижний Новгород", "Нижегородская область"),
        ("250002", "Казань-Пассажирская", "Казань", "Республика Татарстан"),
        ("657005", "Самара", "Самара", "Самарская область"),
        ("810002", "Оренбург", "Оренбург", "Оренбургская область"),
        ("650005", "Уфа", "Уфа", "Республика Башкортостан"),
        ("780102", "Екатеринбург-Пассажирский", "Екатеринбург", "Свердловская область"),
        ("800001", "Челябинск-Главный", "Челябинск", "Челябинская область"),
        ("830001", "Тюмень", "Тюмень", "Тюменская область"),
        ("850001", "Новосибирск-Главный", "Новосибирск", "Новосибирская область"),
        ("580009", "Воронеж-1", "Воронеж", "Воронежская область"),
        ("510105", "Ростов-Главный", "Ростов-на-Дону", "Ростовская область"),
        ("530007", "Адлер", "Сочи", "Краснодарский край"),
        ("620006", "Саратов-1-Пассажирский", "Саратов", "Саратовская область"),
        ("610004", "Волгоград-1", "Волгоград", "Волгоградская область"),
        ("814408", "Орск", "Орск", "Оренбургская область"),
    ]

    stations = {}
    for esr, name, city, region in stations_data:
        st = db.session.scalar(db.select(Station).where(Station.esr_code == esr))
        if not st:
            st = Station(esr_code=esr, name=name, city=city, region=region)
            db.session.add(st)
        stations[esr] = st
    db.session.flush()

    # 2. Поезда и вагоны (8 составов разных категорий)
    trains_spec = [
        ("031У", "Фирменный", [
            (1, "СВ", "1Б", 18, Decimal("2.40")),
            (2, "Купе", "2К", 36, Decimal("1.55")),
            (3, "Купе", "2К", 36, Decimal("1.55")),
            (4, "Плацкарт", "3П", 54, Decimal("1.00")),
            (5, "Плацкарт", "3П", 54, Decimal("1.00")),
        ]),
        ("137У", "Скорый", [
            (1, "Купе", "2К", 36, Decimal("1.45")),
            (2, "Плацкарт", "3П", 54, Decimal("1.00")),
            (3, "Плацкарт", "3П", 54, Decimal("1.00")),
            (4, "Плацкарт", "3П", 54, Decimal("1.00")),
        ]),
        ("755А", "Скоростной", [
            (1, "Сидячий", "1С", 48, Decimal("1.60")),
            (2, "Сидячий", "2С", 66, Decimal("1.10")),
            (3, "Сидячий", "2С", 66, Decimal("1.10")),
            (4, "Сидячий", "2С", 66, Decimal("1.10")),
        ]),
        ("001Г", "Фирменный", [
            (1, "СВ", "1Б", 18, Decimal("2.30")),
            (2, "Купе", "2К", 36, Decimal("1.50")),
            (3, "Купе", "2К", 36, Decimal("1.50")),
            (4, "Плацкарт", "3П", 54, Decimal("1.00")),
        ]),
        ("102С", "Фирменный", [
            (1, "СВ", "1Б", 18, Decimal("2.50")),
            (2, "Купе", "2К", 36, Decimal("1.60")),
            (3, "Купе", "2К", 36, Decimal("1.60")),
            (4, "Плацкарт", "3П", 54, Decimal("1.05")),
        ]),
        ("059У", "Скорый", [
            (1, "Купе", "2К", 36, Decimal("1.40")),
            (2, "Купе", "2К", 36, Decimal("1.40")),
            (3, "Плацкарт", "3П", 54, Decimal("1.00")),
            (4, "Плацкарт", "3П", 54, Decimal("1.00")),
        ]),
        ("013Е", "Скорый", [
            (1, "Купе", "2К", 36, Decimal("1.50")),
            (2, "Плацкарт", "3П", 54, Decimal("1.00")),
            (3, "Плацкарт", "3П", 54, Decimal("1.00")),
            (4, "Плацкарт", "3П", 54, Decimal("1.00")),
        ]),
        ("6697", "Пригородный", [
            (1, "Сидячий", "3О", 60, Decimal("0.85")),
            (2, "Сидячий", "3О", 60, Decimal("0.85")),
            (3, "Сидячий", "3О", 60, Decimal("0.85")),
        ]),
    ]

    trains = {}
    for number, category, carriages_list in trains_spec:
        tr = db.session.scalar(db.select(Train).where(Train.train_number == number))
        if not tr:
            tr = Train(train_number=number, category=category)
            for c_num, c_type, s_class, seats_cnt, coeff in carriages_list:
                tr.carriages.append(Carriage(
                    carriage_number=c_num,
                    carriage_type=c_type,
                    service_class=s_class,
                    seats_count=seats_cnt,
                    price_coeff=coeff,
                ))
            db.session.add(tr)
        trains[number] = tr
    db.session.flush()

    # 3. Маршруты и промежуточные остановки (8 маршрутов)
    routes_spec = [
        ("R-031", "Москва — Оренбург («Оренбуржье»)", Decimal("3.20"), [
            ("191602", 1, 0, 0),
            ("657005", 2, 1054, 25),
            ("810002", 3, 1462, 0),
        ]),
        ("R-137", "Москва — Самара — Оренбург — Орск", Decimal("2.75"), [
            ("191602", 1, 0, 0),
            ("620006", 2, 856, 20),
            ("657005", 3, 1298, 30),
            ("810002", 4, 1716, 25),
            ("814408", 5, 2043, 0),
        ]),
        ("R-755", "Москва — Санкт-Петербург («Сапсан»)", Decimal("4.50"), [
            ("191602", 1, 0, 0),
            ("031807", 2, 650, 0),
        ]),
        ("R-001", "Москва — Нижний Новгород — Казань", Decimal("3.40"), [
            ("191602", 1, 0, 0),
            ("260101", 2, 442, 15),
            ("250002", 3, 793, 0),
        ]),
        ("R-102", "Москва — Воронеж — Ростов-на-Дону — Адлер", Decimal("3.60"), [
            ("191602", 1, 0, 0),
            ("580009", 2, 588, 15),
            ("510105", 3, 1223, 20),
            ("530007", 4, 1762, 0),
        ]),
        ("R-059", "Самара — Уфа — Челябинск — Екатеринбург", Decimal("2.90"), [
            ("657005", 1, 0, 0),
            ("650005", 2, 524, 20),
            ("800001", 3, 987, 25),
            ("780102", 4, 1236, 0),
        ]),
        ("R-013", "Екатеринбург — Тюмень — Новосибирск", Decimal("3.10"), [
            ("780102", 1, 0, 0),
            ("830001", 2, 326, 15),
            ("850001", 3, 1524, 0),
        ]),
        ("R-669", "Оренбург — Орск (Экспресс)", Decimal("2.10"), [
            ("810002", 1, 0, 0),
            ("814408", 2, 327, 0),
        ]),
    ]

    routes = {}
    for code, name, tariff, stops_list in routes_spec:
        rt = db.session.scalar(db.select(Route).where(Route.route_code == code))
        if not rt:
            rt = Route(route_code=code, name=name, base_tariff_per_km=tariff)
            for esr, order, dist, stop_min in stops_list:
                rt.stops.append(RouteStop(
                    station_id=stations[esr].id,
                    stop_order=order,
                    distance_km=dist,
                    stop_duration_min=stop_min,
                ))
            db.session.add(rt)
        routes[code] = rt
    db.session.flush()

    # 4. Рейсы на ближайшие 2 недели (16 рейсов — триггер БД создаст места автоматически)
    base_day = datetime(2026, 12, 18, 0, 0)
    trips_spec = [
        ("R-031", "031У", base_day + timedelta(days=0, hours=17, minutes=10), timedelta(hours=23, minutes=40)),
        ("R-031", "031У", base_day + timedelta(days=3, hours=17, minutes=10), timedelta(hours=23, minutes=40)),
        ("R-137", "137У", base_day + timedelta(days=1, hours=13, minutes=20), timedelta(hours=33, minutes=15)),
        ("R-137", "137У", base_day + timedelta(days=5, hours=13, minutes=20), timedelta(hours=33, minutes=15)),
        ("R-755", "755А", base_day + timedelta(days=0, hours=9, minutes=30), timedelta(hours=3, minutes=55)),
        ("R-755", "755А", base_day + timedelta(days=1, hours=15, minutes=40), timedelta(hours=3, minutes=50)),
        ("R-755", "755А", base_day + timedelta(days=2, hours=19, minutes=30), timedelta(hours=3, minutes=55)),
        ("R-001", "001Г", base_day + timedelta(days=1, hours=20, minutes=50), timedelta(hours=11, minutes=30)),
        ("R-001", "001Г", base_day + timedelta(days=4, hours=20, minutes=50), timedelta(hours=11, minutes=30)),
        ("R-102", "102С", base_day + timedelta(days=2, hours=14, minutes=40), timedelta(hours=23, minutes=50)),
        ("R-102", "102С", base_day + timedelta(days=6, hours=14, minutes=40), timedelta(hours=23, minutes=50)),
        ("R-059", "059У", base_day + timedelta(days=1, hours=18, minutes=15), timedelta(hours=21, minutes=10)),
        ("R-059", "059У", base_day + timedelta(days=4, hours=18, minutes=15), timedelta(hours=21, minutes=10)),
        ("R-013", "013Е", base_day + timedelta(days=2, hours=21, minutes=0), timedelta(hours=20, minutes=45)),
        ("R-669", "6697", base_day + timedelta(days=0, hours=16, minutes=35), timedelta(hours=4, minutes=35)),
        ("R-669", "6697", base_day + timedelta(days=1, hours=16, minutes=35), timedelta(hours=4, minutes=35)),
    ]

    for r_code, t_num, dep_dt, duration in trips_spec:
        arr_dt = dep_dt + duration
        exists = db.session.scalar(
            db.select(Trip).where(
                Trip.route_id == routes[r_code].id,
                Trip.train_id == trains[t_num].id,
                Trip.planned_departure == dep_dt,
            )
        )
        if not exists:
            db.session.add(Trip(py
                route_id=routes[r_code].id,
                train_id=trains[t_num].id,
                planned_departure=dep_dt,
                planned_arrival=arr_dt,
            ))

    db.session.commit()
    print("Готово: станции, поезда, вагоны, маршруты с остановками и рейсы добавлены.")


if __name__ == "__main__":
    app = create_app()
    with app.app_context():
        seed_data()
