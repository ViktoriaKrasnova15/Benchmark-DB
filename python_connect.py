# подлючение к бд через питон
import psycopg2

DB_CONFIG = {
    "dbname": "translation_benchmark",
    "user": "bench_admin",
    "password": "admin123",
    "host": "localhost",
    "port": "5433"
}

def main():
    try:
        # подключаемся к БД
        conn = psycopg2.connect(**DB_CONFIG)
        cur = conn.cursor()

        # считаем таблицу с моделями
        cur.execute("SELECT name, provider FROM models")
        for row in cur.fetchall():
            print(f"  модель: {row[0]} провайдер: {row[1]}")

        # добавим документ
        cur.execute("""
            INSERT INTO documents (format, original_text, reference_translation)
            VALUES (%s, %s, %s) RETURNING id
        """, ('html', '<h1>Good morning</h1><p>How are you?</p>', '<h1>Доброе утро</h1><p>Как дела?</p>'))
        new_id = cur.fetchone()[0]
        conn.commit()
        print(f"добавлен документ id={new_id}")

        # удалим добавленный документ
        cur.execute("DELETE FROM documents WHERE id = %s", (new_id,))
        conn.commit()
        print("документ удален")

    except Exception as e:
        print(f"ошибка: {e}")
        if 'conn' in locals(): conn.rollback()
    finally:
        if 'cur' in locals(): cur.close() # закрываем курсор
        if 'conn' in locals(): conn.close() # закрываем связь с бд

if __name__ == "__main__":
    main()