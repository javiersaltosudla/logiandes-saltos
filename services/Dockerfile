# Imagen unica para todos los servicios de LogiAndes (Tarea 5). El servicio se elige con el comando.
FROM python:3.12-slim
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY logiandes/ logiandes/
COPY scripts/inyectar.py scripts/probar-permisos.py scripts/
# Usuario sin privilegios dentro del contenedor.
RUN useradd --uid 10001 --no-create-home servicio
USER servicio
CMD ["python", "-m", "logiandes.consumidor"]
