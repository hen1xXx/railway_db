from decimal import Decimal
from sqlalchemy import String, Integer, Numeric, ForeignKey, UniqueConstraint, CheckConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.extensions import db


class Station(db.Model):
    __tablename__ = "stations"

    id: Mapped[int] = mapped_column(primary_key=True)
    esr_code: Mapped[str] = mapped_column(String(6), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(100), nullable=False)
    city: Mapped[str] = mapped_column(String(100), nullable=False)
    region: Mapped[str] = mapped_column(String(100), nullable=False)


class Route(db.Model):
    __tablename__ = "routes"
    __table_args__ = (
        CheckConstraint("base_tariff_per_km > 0", name="ck_route_tariff_positive"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    route_code: Mapped[str] = mapped_column(String(20), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(150), nullable=False)
    base_tariff_per_km: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)

    stops: Mapped[list["RouteStop"]] = relationship(
        back_populates="route", cascade="all, delete-orphan", order_by="RouteStop.stop_order"
    )


class RouteStop(db.Model):
    __tablename__ = "route_stops"
    __table_args__ = (
        UniqueConstraint("route_id", "stop_order", name="uq_route_stop_order"),
        UniqueConstraint("route_id", "station_id", name="uq_route_station"),
        CheckConstraint("stop_order > 0", name="ck_stop_order_positive"),
        CheckConstraint("distance_km >= 0", name="ck_distance_non_negative"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    route_id: Mapped[int] = mapped_column(ForeignKey("routes.id", ondelete="CASCADE"), nullable=False)
    station_id: Mapped[int] = mapped_column(ForeignKey("stations.id"), nullable=False)
    stop_order: Mapped[int] = mapped_column(Integer, nullable=False)
    distance_km: Mapped[int] = mapped_column(Integer, nullable=False)
    stop_duration_min: Mapped[int] = mapped_column(Integer, default=0, nullable=False)

    route: Mapped["Route"] = relationship(back_populates="stops")
    station: Mapped["Station"] = relationship()


class Train(db.Model):
    __tablename__ = "trains"
    __table_args__ = (
        CheckConstraint(
            "category IN ('Фирменный', 'Скорый', 'Скоростной', 'Пригородный')",
            name="ck_train_category"
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    train_number: Mapped[str] = mapped_column(String(10), unique=True, nullable=False)
    category: Mapped[str] = mapped_column(String(30), nullable=False)

    carriages: Mapped[list["Carriage"]] = relationship(
        back_populates="train", cascade="all, delete-orphan", order_by="Carriage.carriage_number"
    )


class Carriage(db.Model):
    __tablename__ = "carriages"
    __table_args__ = (
        UniqueConstraint("train_id", "carriage_number", name="uq_train_carriage_num"),
        CheckConstraint("carriage_number > 0", name="ck_carriage_num_positive"),
        CheckConstraint("seats_count > 0", name="ck_seats_count_positive"),
        CheckConstraint("carriage_type IN ('Плацкарт', 'Купе', 'СВ', 'Сидячий')", name="ck_carriage_type"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    train_id: Mapped[int] = mapped_column(ForeignKey("trains.id", ondelete="CASCADE"), nullable=False)
    carriage_number: Mapped[int] = mapped_column(Integer, nullable=False)
    carriage_type: Mapped[str] = mapped_column(String(20), nullable=False)
    service_class: Mapped[str] = mapped_column(String(10), nullable=False)
    seats_count: Mapped[int] = mapped_column(Integer, nullable=False)
    price_coeff: Mapped[Decimal] = mapped_column(Numeric(4, 2), default=Decimal("1.00"), nullable=False)

    train: Mapped["Train"] = relationship(back_populates="carriages")