from datetime import datetime, date
from decimal import Decimal
from sqlalchemy import String, Date, DateTime, Numeric, ForeignKey, CheckConstraint, func
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.extensions import db


class Passenger(db.Model):
    __tablename__ = "passengers"

    id: Mapped[int] = mapped_column(primary_key=True)
    full_name: Mapped[str] = mapped_column(String(150), nullable=False)
    doc_series_number: Mapped[str] = mapped_column(String(30), unique=True, nullable=False)
    birth_date: Mapped[date] = mapped_column(Date, nullable=False)
    phone: Mapped[str | None] = mapped_column(String(20), nullable=True)
    email: Mapped[str | None] = mapped_column(String(100), nullable=True)


class Ticket(db.Model):
    __tablename__ = "tickets"
    __table_args__ = (
        CheckConstraint("price >= 0", name="ck_ticket_price_non_negative"),
        CheckConstraint(
            "status IN ('Оформлен', 'Оплачен', 'Возвращен', 'Поездка завершена')",
            name="ck_ticket_status"
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    trip_id: Mapped[int] = mapped_column(ForeignKey("trips.id"), nullable=False)
    seat_id: Mapped[int] = mapped_column(ForeignKey("trip_seats.id"), nullable=False)
    passenger_id: Mapped[int] = mapped_column(ForeignKey("passengers.id"), nullable=False)
    departure_station_id: Mapped[int] = mapped_column(ForeignKey("stations.id"), nullable=False)
    arrival_station_id: Mapped[int] = mapped_column(ForeignKey("stations.id"), nullable=False)
    price: Mapped[Decimal] = mapped_column(Numeric(10, 2), nullable=False)
    status: Mapped[str] = mapped_column(String(20), default="Оформлен", nullable=False)
    purchase_date: Mapped[datetime] = mapped_column(DateTime, server_default=func.now(), nullable=False)
    cashier_id: Mapped[int | None] = mapped_column(ForeignKey("users.id"), nullable=True)

    trip: Mapped["Trip"] = relationship()
    seat: Mapped["TripSeat"] = relationship()
    passenger: Mapped["Passenger"] = relationship()
    departure_station: Mapped["Station"] = relationship(foreign_keys=[departure_station_id])
    arrival_station: Mapped["Station"] = relationship(foreign_keys=[arrival_station_id])