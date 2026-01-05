-- =============================================================================
-- Script de Dados de Teste para POC de Replicação PostgreSQL
-- =============================================================================
-- Este script deve ser executado no MASTER para criar dados de teste

-- Criar tabela de produtos (exemplo de dados de negócio)
CREATE TABLE IF NOT EXISTS products (
    id SERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    price DECIMAL(10, 2) NOT NULL,
    stock_quantity INTEGER DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Criar tabela de vendas (exemplo de dados transacionais)
CREATE TABLE IF NOT EXISTS sales (
    id SERIAL PRIMARY KEY,
    product_id INTEGER REFERENCES products(id),
    quantity INTEGER NOT NULL,
    total_price DECIMAL(10, 2) NOT NULL,
    sale_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Criar tabela de métricas (exemplo de dados analíticos)
CREATE TABLE IF NOT EXISTS daily_metrics (
    id SERIAL PRIMARY KEY,
    metric_date DATE NOT NULL,
    total_sales DECIMAL(12, 2),
    total_orders INTEGER,
    average_ticket DECIMAL(10, 2),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Inserir dados de produtos
INSERT INTO products (name, description, price, stock_quantity) VALUES
    ('Notebook Pro', 'Notebook de alta performance para profissionais', 4599.99, 50),
    ('Mouse Gamer', 'Mouse com sensor de alta precisão', 299.99, 200),
    ('Teclado Mecânico', 'Teclado mecânico RGB com switches blue', 449.99, 150),
    ('Monitor 27"', 'Monitor IPS 4K para design', 2199.99, 30),
    ('Headset Wireless', 'Headset sem fio com cancelamento de ruído', 599.99, 100),
    ('Webcam HD', 'Webcam 1080p para videoconferências', 349.99, 75),
    ('SSD 1TB', 'SSD NVMe de alta velocidade', 699.99, 120),
    ('Cadeira Gamer', 'Cadeira ergonômica para longas sessões', 1299.99, 25),
    ('Hub USB-C', 'Hub multiportas com HDMI e Ethernet', 249.99, 180),
    ('Mousepad XL', 'Mousepad grande para setup completo', 89.99, 300);

-- Inserir dados de vendas
INSERT INTO sales (product_id, quantity, total_price) VALUES
    (1, 2, 9199.98),
    (2, 5, 1499.95),
    (3, 3, 1349.97),
    (4, 1, 2199.99),
    (5, 4, 2399.96),
    (1, 1, 4599.99),
    (6, 2, 699.98),
    (7, 3, 2099.97),
    (8, 1, 1299.99),
    (9, 6, 1499.94),
    (10, 10, 899.90),
    (2, 3, 899.97),
    (3, 2, 899.98),
    (5, 1, 599.99),
    (7, 2, 1399.98);

-- Inserir métricas diárias
INSERT INTO daily_metrics (metric_date, total_sales, total_orders, average_ticket) VALUES
    (CURRENT_DATE - INTERVAL '7 days', 15420.50, 45, 342.68),
    (CURRENT_DATE - INTERVAL '6 days', 18230.75, 52, 350.59),
    (CURRENT_DATE - INTERVAL '5 days', 12890.30, 38, 339.22),
    (CURRENT_DATE - INTERVAL '4 days', 21540.80, 61, 353.13),
    (CURRENT_DATE - INTERVAL '3 days', 19870.25, 55, 361.28),
    (CURRENT_DATE - INTERVAL '2 days', 16750.90, 48, 348.98),
    (CURRENT_DATE - INTERVAL '1 day', 22340.60, 63, 354.61),
    (CURRENT_DATE, 8520.45, 24, 355.02);

-- Criar índices para melhorar performance de consultas analíticas
CREATE INDEX IF NOT EXISTS idx_sales_date ON sales(sale_date);
CREATE INDEX IF NOT EXISTS idx_sales_product ON sales(product_id);
CREATE INDEX IF NOT EXISTS idx_metrics_date ON daily_metrics(metric_date);

-- Exibir resumo dos dados criados
SELECT 'Produtos' as tabela, COUNT(*) as registros FROM products
UNION ALL
SELECT 'Vendas' as tabela, COUNT(*) as registros FROM sales
UNION ALL
SELECT 'Métricas Diárias' as tabela, COUNT(*) as registros FROM daily_metrics;

-- Query exemplo para Power BI (executar na réplica)
-- Esta query simula um relatório de vendas por produto
SELECT 
    p.name as produto,
    SUM(s.quantity) as quantidade_vendida,
    SUM(s.total_price) as receita_total,
    AVG(s.total_price / s.quantity) as preco_medio
FROM sales s
JOIN products p ON s.product_id = p.id
GROUP BY p.id, p.name
ORDER BY receita_total DESC;

