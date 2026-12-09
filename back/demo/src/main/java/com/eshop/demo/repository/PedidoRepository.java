package com.eshop.demo.repository;

import com.eshop.demo.entity.Pedido;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface PedidoRepository extends JpaRepository<Pedido, Long> {

    @EntityGraph(attributePaths = {"itens", "itens.produto"})
    List<Pedido> findByUsuarioEmailOrderByDataDesc(String email);
}
