-- ============================================================
-- Banco de dados do e-commerce de eletrônicos
-- Executado automaticamente pelo MariaDB/MySQL na primeira inicialização
-- ============================================================

CREATE DATABASE IF NOT EXISTS lojadb
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;

USE lojadb;

SET NAMES utf8mb4;

-- ============================================================
-- Categoria
-- ============================================================
CREATE TABLE IF NOT EXISTS categoria (
    id   BIGINT       NOT NULL AUTO_INCREMENT,
    nome VARCHAR(100) NOT NULL,
    PRIMARY KEY (id)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_unicode_ci;

-- ============================================================
-- Usuário
-- ============================================================
CREATE TABLE IF NOT EXISTS usuario (
    id         BIGINT       NOT NULL AUTO_INCREMENT,
    nome       VARCHAR(120) NOT NULL,
    email      VARCHAR(150) NOT NULL,
    senha_hash VARCHAR(255) NOT NULL,
    papel      VARCHAR(20)  NOT NULL DEFAULT 'CLIENTE',
    PRIMARY KEY (id),
    CONSTRAINT uk_usuario_email UNIQUE (email),
    CONSTRAINT ck_usuario_papel CHECK (papel IN ('ADMIN', 'CLIENTE'))
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_unicode_ci;

-- ============================================================
-- Produto
-- ============================================================
CREATE TABLE IF NOT EXISTS produto (
    id           BIGINT        NOT NULL AUTO_INCREMENT,
    nome         VARCHAR(150)  NOT NULL,
    descricao    VARCHAR(2000) NULL,
    marca        VARCHAR(100)  NULL,
    preco        DECIMAL(12,2) NOT NULL,
    preco_pix    DECIMAL(12,2) NULL,
    estoque      INT           NOT NULL DEFAULT 0,
    imagem_url   VARCHAR(500)  NULL,
    categoria_id BIGINT        NOT NULL,
    versao       BIGINT        NOT NULL DEFAULT 0,
    PRIMARY KEY (id),
    CONSTRAINT fk_produto_categoria
        FOREIGN KEY (categoria_id) REFERENCES categoria (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT ck_produto_preco CHECK (preco >= 0),
    CONSTRAINT ck_produto_preco_pix CHECK (preco_pix IS NULL OR preco_pix >= 0),
    CONSTRAINT ck_produto_estoque CHECK (estoque >= 0)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_unicode_ci;

-- ============================================================
-- Pedido
-- ============================================================
CREATE TABLE IF NOT EXISTS pedido (
    id         BIGINT        NOT NULL AUTO_INCREMENT,
    usuario_id BIGINT        NOT NULL,
    data       DATETIME(6)   NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
    total      DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    status     VARCHAR(20)   NOT NULL DEFAULT 'CRIADO',
    PRIMARY KEY (id),
    CONSTRAINT fk_pedido_usuario
        FOREIGN KEY (usuario_id) REFERENCES usuario (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT ck_pedido_status
        CHECK (status IN ('CRIADO', 'CONFIRMADO', 'CANCELADO', 'CONCLUIDO')),
    CONSTRAINT ck_pedido_total CHECK (total >= 0)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_unicode_ci;

-- ============================================================
-- Item do pedido
-- ============================================================
CREATE TABLE IF NOT EXISTS item_pedido (
    id             BIGINT        NOT NULL AUTO_INCREMENT,
    pedido_id      BIGINT        NOT NULL,
    produto_id     BIGINT        NOT NULL,
    quantidade     INT           NOT NULL,
    preco_unitario DECIMAL(12,2) NOT NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_item_pedido_pedido
        FOREIGN KEY (pedido_id) REFERENCES pedido (id)
        ON UPDATE RESTRICT
        ON DELETE CASCADE,
    CONSTRAINT fk_item_pedido_produto
        FOREIGN KEY (produto_id) REFERENCES produto (id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,
    CONSTRAINT ck_item_pedido_quantidade CHECK (quantidade > 0),
    CONSTRAINT ck_item_pedido_preco CHECK (preco_unitario >= 0)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_unicode_ci;
