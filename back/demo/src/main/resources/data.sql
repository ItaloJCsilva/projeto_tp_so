-- Dados iniciais do catálogo.
-- IDs fixos + INSERT IGNORE evitam duplicação a cada reinício da aplicação.

INSERT IGNORE INTO categoria (id, nome) VALUES
    (1, 'Placas de Vídeo'),
    (2, 'Processadores'),
    (3, 'Memória RAM'),
    (4, 'SSD'),
    (5, 'Periféricos');

INSERT IGNORE INTO produto (id, nome, descricao, marca, preco, preco_pix, estoque, imagem_url, categoria_id, versao) VALUES
    (1, 'Placa de Vídeo RTX 4060 8GB', 'Placa de vídeo GeForce RTX 4060 com 8GB GDDR6, ray tracing e DLSS 3 para jogos em 1080p.', 'NVIDIA', 2299.00, 2069.10, 18, 'https://placehold.co/400x400?text=RTX+4060', 1, 0),
    (2, 'Placa de Vídeo RTX 4060 Ti 8GB', 'Placa de vídeo GeForce RTX 4060 Ti com 8GB GDDR6, ideal para jogos em 1080p e 1440p.', 'NVIDIA', 2799.00, 2519.10, 12, 'https://placehold.co/400x400?text=RTX+4060+Ti', 1, 0),
    (3, 'Placa de Vídeo RTX 4070 SUPER 12GB', 'Placa de vídeo GeForce RTX 4070 SUPER com 12GB GDDR6X e alto desempenho em 1440p.', 'NVIDIA', 4299.00, 3869.10, 9, 'https://placehold.co/400x400?text=RTX+4070+SUPER', 1, 0),
    (4, 'Placa de Vídeo RX 7600 8GB', 'Placa de vídeo Radeon RX 7600 com 8GB GDDR6 e suporte a FSR para jogos em 1080p.', 'AMD', 1899.00, 1709.10, 15, 'https://placehold.co/400x400?text=RX+7600', 1, 0),
    (5, 'Placa de Vídeo RX 7800 XT 16GB', 'Placa de vídeo Radeon RX 7800 XT com 16GB GDDR6, indicada para 1440p com qualidade alta.', 'AMD', 3799.00, 3419.10, 7, 'https://placehold.co/400x400?text=RX+7800+XT', 1, 0),
    (6, 'Placa de Vídeo RTX 4090 24GB', 'Placa de vídeo GeForce RTX 4090 com 24GB GDDR6X para 4K, criação de conteúdo e IA.', 'NVIDIA', 12999.00, 11699.10, 5, 'https://placehold.co/400x400?text=RTX+4090', 1, 0);

INSERT IGNORE INTO produto (id, nome, descricao, marca, preco, preco_pix, estoque, imagem_url, categoria_id, versao) VALUES
    (7, 'Processador Ryzen 5 5600', 'Processador AMD Ryzen 5 5600, 6 núcleos e 12 threads, socket AM4, até 4.4GHz.', 'AMD', 899.00, 809.10, 32, 'https://placehold.co/400x400?text=Ryzen+5+5600', 2, 0),
    (8, 'Processador Ryzen 7 5700X', 'Processador AMD Ryzen 7 5700X, 8 núcleos e 16 threads, socket AM4, até 4.6GHz.', 'AMD', 1199.00, 1079.10, 24, 'https://placehold.co/400x400?text=Ryzen+7+5700X', 2, 0),
    (9, 'Processador Ryzen 5 7600', 'Processador AMD Ryzen 5 7600, 6 núcleos e 12 threads, socket AM5, até 5.1GHz.', 'AMD', 1399.00, 1259.10, 20, 'https://placehold.co/400x400?text=Ryzen+5+7600', 2, 0),
    (10, 'Processador Core i5-12400F', 'Processador Intel Core i5-12400F, 6 núcleos e 12 threads, socket LGA1700, até 4.4GHz.', 'Intel', 799.00, 719.10, 30, 'https://placehold.co/400x400?text=i5-12400F', 2, 0),
    (11, 'Processador Core i5-13400F', 'Processador Intel Core i5-13400F, 10 núcleos e 16 threads, socket LGA1700, até 4.6GHz.', 'Intel', 1199.00, 1079.10, 22, 'https://placehold.co/400x400?text=i5-13400F', 2, 0),
    (12, 'Processador Core i7-13700K', 'Processador Intel Core i7-13700K, 16 núcleos e 24 threads, socket LGA1700, até 5.4GHz.', 'Intel', 2599.00, 2339.10, 10, 'https://placehold.co/400x400?text=i7-13700K', 2, 0);

INSERT IGNORE INTO produto (id, nome, descricao, marca, preco, preco_pix, estoque, imagem_url, categoria_id, versao) VALUES
    (13, 'Memória DDR4 16GB (2x8GB) 3200MHz', 'Kit de memória Kingston Fury Beast DDR4, 16GB (2x8GB), 3200MHz, CL16.', 'Kingston', 279.00, 251.10, 40, 'https://placehold.co/400x400?text=DDR4+16GB', 3, 0),
    (14, 'Memória DDR4 16GB (2x8GB) 3600MHz RGB', 'Kit Corsair Vengeance RGB Pro DDR4, 16GB (2x8GB), 3600MHz, com iluminação RGB.', 'Corsair', 349.00, 314.10, 28, 'https://placehold.co/400x400?text=DDR4+RGB', 3, 0),
    (15, 'Memória DDR5 16GB (2x8GB) 6000MHz', 'Kit Kingston Fury Beast DDR5, 16GB (2x8GB), 6000MHz, CL36, para plataformas AM5 e LGA1700.', 'Kingston', 499.00, 449.10, 25, 'https://placehold.co/400x400?text=DDR5+16GB', 3, 0),
    (16, 'Memória DDR5 32GB (2x16GB) 6000MHz', 'Kit Corsair Vengeance DDR5, 32GB (2x16GB), 6000MHz, ideal para jogos e produtividade.', 'Corsair', 899.00, 809.10, 14, 'https://placehold.co/400x400?text=DDR5+32GB', 3, 0),
    (17, 'Memória DDR4 8GB 2666MHz', 'Memória Crucial DDR4 de 8GB, 2666MHz, para upgrades simples e computadores de escritório.', 'Crucial', 149.00, 134.10, 50, 'https://placehold.co/400x400?text=DDR4+8GB', 3, 0),
    (18, 'Memória DDR5 32GB (2x16GB) 5600MHz', 'Kit Kingston Fury DDR5, 32GB (2x16GB), 5600MHz, com perfil EXPO e XMP.', 'Kingston', 849.00, 764.10, 16, 'https://placehold.co/400x400?text=DDR5+5600', 3, 0);

INSERT IGNORE INTO produto (id, nome, descricao, marca, preco, preco_pix, estoque, imagem_url, categoria_id, versao) VALUES
    (19, 'SSD NVMe 1TB Kingston NV2', 'SSD NVMe PCIe 4.0 de 1TB, leituras de até 3500MB/s, formato M.2 2280.', 'Kingston', 449.00, 404.10, 35, 'https://placehold.co/400x400?text=SSD+NVMe+1TB', 4, 0),
    (20, 'SSD NVMe 2TB Kingston NV2', 'SSD NVMe PCIe 4.0 de 2TB, leituras de até 3500MB/s, formato M.2 2280.', 'Kingston', 899.00, 809.10, 18, 'https://placehold.co/400x400?text=SSD+NVMe+2TB', 4, 0),
    (21, 'SSD SATA 480GB Crucial BX500', 'SSD SATA III de 480GB, leituras de até 540MB/s, formato 2.5 polegadas.', 'Crucial', 199.00, 179.10, 45, 'https://placehold.co/400x400?text=SSD+480GB', 4, 0),
    (22, 'SSD NVMe 500GB WD Blue SN580', 'SSD NVMe PCIe 4.0 de 500GB, leituras de até 4000MB/s, formato M.2 2280.', 'Western Digital', 279.00, 251.10, 38, 'https://placehold.co/400x400?text=SSD+500GB', 4, 0),
    (23, 'SSD NVMe 1TB Samsung 990 PRO', 'SSD NVMe PCIe 4.0 de 1TB, leituras de até 7450MB/s, para alto desempenho.', 'Samsung', 599.00, 539.10, 20, 'https://placehold.co/400x400?text=SSD+990+PRO', 4, 0),
    (24, 'SSD SATA 1TB Crucial BX500', 'SSD SATA III de 1TB, leituras de até 540MB/s, formato 2.5 polegadas.', 'Crucial', 399.00, 359.10, 26, 'https://placehold.co/400x400?text=SSD+1TB', 4, 0);

INSERT IGNORE INTO produto (id, nome, descricao, marca, preco, preco_pix, estoque, imagem_url, categoria_id, versao) VALUES
    (25, 'Mouse Gamer 16000 DPI', 'Mouse gamer com sensor de 16000 DPI, 7 botões programáveis e iluminação RGB.', 'Redragon', 159.00, 143.10, 40, 'https://placehold.co/400x400?text=Mouse+Gamer', 5, 0),
    (26, 'Teclado Mecânico RGB', 'Teclado mecânico com switches azuis, layout ABNT2 e iluminação RGB.', 'Redragon', 299.00, 269.10, 30, 'https://placehold.co/400x400?text=Teclado+Mecanico', 5, 0),
    (27, 'Headset Gamer 7.1', 'Headset gamer com som surround 7.1, microfone removível e espuma memory foam.', 'HyperX', 249.00, 224.10, 25, 'https://placehold.co/400x400?text=Headset+Gamer', 5, 0),
    (28, 'Monitor Gamer 24 polegadas 144Hz', 'Monitor gamer de 24 polegadas, Full HD, 144Hz, 1ms e painel IPS.', 'LG', 1099.00, 989.10, 12, 'https://placehold.co/400x400?text=Monitor+144Hz', 5, 0),
    (29, 'Mousepad Gamer XXL', 'Mousepad extra grande com base antiderrapante e bordas costuradas.', 'Redragon', 59.00, 53.10, 50, 'https://placehold.co/400x400?text=Mousepad+XXL', 5, 0),
    (30, 'Webcam Full HD 1080p', 'Webcam Full HD 1080p com microfone integrado e foco automático.', 'Logitech', 249.00, 224.10, 20, 'https://placehold.co/400x400?text=Webcam+1080p', 5, 0);
