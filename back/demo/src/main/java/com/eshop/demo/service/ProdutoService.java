package com.eshop.demo.service;

import com.eshop.demo.dto.ProdutoRequest;
import com.eshop.demo.dto.ProdutoResponse;
import com.eshop.demo.entity.Categoria;
import com.eshop.demo.entity.Produto;
import com.eshop.demo.exception.RecursoNaoEncontradoException;
import com.eshop.demo.repository.CategoriaRepository;
import com.eshop.demo.repository.ProdutoRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;

@Service
@RequiredArgsConstructor
public class ProdutoService {

    private static final BigDecimal DESCONTO_PIX = new BigDecimal("0.90");

    private final ProdutoRepository produtoRepository;
    private final CategoriaRepository categoriaRepository;

    @Transactional(readOnly = true)
    public Page<ProdutoResponse> listar(Long categoriaId, String busca, int pagina, int tamanho) {
        String termo = (busca == null || busca.isBlank()) ? null : busca.trim();
        Pageable pageable = PageRequest.of(pagina, tamanho, Sort.by(Sort.Direction.ASC, "nome"));
        return produtoRepository.buscar(categoriaId, termo, pageable).map(this::paraResponse);
    }

    @Transactional(readOnly = true)
    public ProdutoResponse buscarPorId(Long id) {
        return paraResponse(buscarEntidade(id));
    }

    @Transactional
    public ProdutoResponse criar(ProdutoRequest request) {
        Produto produto = new Produto();
        aplicarDados(produto, request);
        return paraResponse(produtoRepository.save(produto));
    }

    @Transactional
    public ProdutoResponse atualizar(Long id, ProdutoRequest request) {
        Produto produto = buscarEntidade(id);
        aplicarDados(produto, request);
        return paraResponse(produtoRepository.save(produto));
    }

    @Transactional
    public void excluir(Long id) {
        Produto produto = buscarEntidade(id);
        produtoRepository.delete(produto);
        produtoRepository.flush();
    }

    private Produto buscarEntidade(Long id) {
        return produtoRepository.findById(id)
                .orElseThrow(() -> new RecursoNaoEncontradoException("Produto não encontrado."));
    }

    private void aplicarDados(Produto produto, ProdutoRequest request) {
        Categoria categoria = categoriaRepository.findById(request.categoriaId())
                .orElseThrow(() -> new RecursoNaoEncontradoException("Categoria não encontrada."));

        produto.setNome(request.nome().trim());
        produto.setDescricao(request.descricao());
        produto.setMarca(request.marca());
        produto.setPreco(request.preco().setScale(2, RoundingMode.HALF_UP));

        BigDecimal precoPix = request.precoPix() != null
                ? request.precoPix()
                : request.preco().multiply(DESCONTO_PIX);
        produto.setPrecoPix(precoPix.setScale(2, RoundingMode.HALF_UP));

        produto.setEstoque(request.estoque());
        produto.setImagemUrl(request.imagemUrl());
        produto.setCategoria(categoria);
    }

    private ProdutoResponse paraResponse(Produto produto) {
        Categoria categoria = produto.getCategoria();
        return new ProdutoResponse(
                produto.getId(),
                produto.getNome(),
                produto.getDescricao(),
                produto.getMarca(),
                produto.getPreco(),
                produto.getPrecoPix(),
                produto.getEstoque(),
                produto.getImagemUrl(),
                categoria.getId(),
                categoria.getNome()
        );
    }
}
