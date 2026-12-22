package com.eshop.demo.repository;

import com.eshop.demo.entity.Produto;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface ProdutoRepository extends JpaRepository<Produto, Long> {

    @EntityGraph(attributePaths = "categoria")
    @Query("""
            SELECT p FROM Produto p
            WHERE (:categoriaId IS NULL OR p.categoria.id = :categoriaId)
              AND (:busca IS NULL OR LOWER(p.nome) LIKE LOWER(CONCAT('%', :busca, '%')))
            """)
    Page<Produto> buscar(@Param("categoriaId") Long categoriaId,
                         @Param("busca") String busca,
                         Pageable pageable);
}
