# Что делает API: Предоставляет 3 эндпоинта для работы с бенчмарком
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field
import psycopg2

app = FastAPI(title="Translation Benchmark API")

# валидация входных данных (pydantic модель), троеточием обозначены обязательные поля
class DocumentCreate(BaseModel):
    format: str = Field(..., pattern="^(html|xml|json|markdown|plain)$")
    original_text: str = Field(..., min_length=1)
    reference_translation: str | None = None

def get_db(): # соединяемся с БД
    return psycopg2.connect(dbname="translation_benchmark", user="bench_admin", 
                            password="admin123", host="localhost", port=5433)

# получаем список документов
@app.get("/documents")
def get_documents():
    conn = get_db()
    cur = conn.cursor()
    cur.execute("SELECT id, format, original_text FROM documents")
    rows = cur.fetchall()
    conn.close()
    return [{"id": r[0], "format": r[1], "text": r[2]} for r in rows]

# добавляем доукмент
@app.post("/documents", status_code=201)
def create_document(doc: DocumentCreate):
    conn = get_db()
    cur = conn.cursor()
    try:
        cur.execute("""
            INSERT INTO documents (format, original_text, reference_translation)
            VALUES (%s, %s, %s) RETURNING id
        """, (doc.format, doc.original_text, doc.reference_translation))
        conn.commit()
        return {"id": cur.fetchone()[0], "message": "Документ добавлен"}
    except psycopg2.Error as e:
        conn.rollback()
        raise HTTPException(status_code=400, detail=str(e))
    finally:
        conn.close()

# ранжируем модели по среднему BLEU
@app.get("/leaderboard")
def get_leaderboard():
    conn = get_db()
    cur = conn.cursor()
    cur.execute("""
        SELECT m.name, AVG(e.score) AS avg_bleu,
               RANK() OVER (ORDER BY AVG(e.score) DESC) AS rank
        FROM models m
        JOIN translations t ON m.id = t.model_id
        JOIN evaluations e ON t.id = e.translation_id
        WHERE e.metric_name = 'BLEU'
        GROUP BY m.id, m.name
        ORDER BY rank
    """)
    rows = cur.fetchall()
    conn.close()
    return [{"rank": r[2], "model": r[0], "avg_bleu": float(r[1])} for r in rows]

# в коде для диплома предполагается добавить аналогичные эндпоинты для добавления моделец и переводов
