package com.eshop.demo.service;

import com.eshop.demo.dto.CategoriaResponse;
import com.eshop.demo.repository.CategoriaRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

@Service
@RequiredArgsConstructor
public class CategoriaService {

    private final CategoriaRepository categoriaRepository;

    @Transactional(readOnly = true)
    public List<CategoriaResponse> listar() {
        return categoriaRepository.findAll(Sort.by(Sort.Direction.ASC, "nome"))
                .stream()
                .map(categoria -> new CategoriaResponse(categoria.getId(), categoria.getNome()))
                .toList();
    }
}
