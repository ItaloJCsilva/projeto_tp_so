package com.eshop.demo.controller;

import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/teste")
public class TesteController {

    @GetMapping(value = "/cpu", produces = MediaType.TEXT_PLAIN_VALUE)
    public String cpu() {
        long fim = System.nanoTime() + 1_000_000_000L;
        double acumulador = 0;
        long base = 0;

        while (System.nanoTime() < fim) {
            for (int i = 0; i < 10_000; i++) {
                double valor = base + i;
                acumulador += Math.sqrt(valor) + Math.sin(valor);
            }
            base += 10_000;
        }

        if (acumulador == Double.POSITIVE_INFINITY) {
            return "erro";
        }
        return "ok";
    }
}
