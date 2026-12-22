package com.eshop.demo.controller;

import com.eshop.demo.dto.PedidoRequest;
import com.eshop.demo.dto.PedidoResponse;
import com.eshop.demo.service.PedidoService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/pedidos")
@RequiredArgsConstructor
public class PedidoController {

    private final PedidoService pedidoService;

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public PedidoResponse criar(@Valid @RequestBody PedidoRequest request, Authentication authentication) {
        return pedidoService.criar(request, authentication.getName());
    }

    @GetMapping("/meus")
    public List<PedidoResponse> listarMeus(Authentication authentication) {
        return pedidoService.listarMeus(authentication.getName());
    }
}
