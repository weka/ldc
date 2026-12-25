//===-- unwinderrors.cpp --------------------------------------------------===//
//
//                         LDC – the LLVM D compiler
//
// This file is distributed under the BSD-style LDC license. See the LICENSE
// file for details.
//
//===----------------------------------------------------------------------===//
//
// Code generation that exists only for -funwind-errors: unwind guards for
// values that are built but not yet owned, protected destructor chains and the
// runtime markers.
//
//===----------------------------------------------------------------------===//

#include "dmd/aggregate.h"
#include "dmd/declaration.h"
#include "dmd/errors.h"
#include "dmd/expression.h"
#include "dmd/id.h"
#include "dmd/identifier.h"
#include "dmd/module.h"
#include "dmd/statement.h"
#include "gen/funcgenstate.h"
#include "gen/irstate.h"
#include "gen/llvmhelpers.h"
#include "gen/mangling.h"
#include "gen/tollvm.h"
#include "ir/iraggr.h"
#include "ir/irfunction.h"
#include <algorithm>
#include <cstring>

namespace {
// The struct whose destructor guards a value of `type`, with the number of
// struct values in it in `count`, or null when the type needs no guard.
StructDeclaration *guardedStruct(Type *type, uint64_t &count) {
  auto ts = type->baseElemOf()->isTypeStruct();
  if (!ts)
    return nullptr;
  StructDeclaration *sd = ts->sym;
  if (!sd->dtor || (sd->dtor->storage_class & STCdisable))
    return nullptr;
  count = type->size() / sd->type->size();
  return count > 0 ? sd : nullptr;
}

// The druntime function that destroys the values a guard covers.
llvm::Function *getUnwindDestroyFunction() {
  const std::string name = getIRMangledFuncName("_d_unwind_destroy", LINK::c);
  if (llvm::Function *fn = gIR->module.getFunction(name))
    return fn;
  LLType *const ptrTy = getVoidPtrType();
  LLType *const sizeTy = DtoSize_t();
  LLType *const voidTy = LLType::getVoidTy(gIR->context());
  // With typed pointers, this must be the type of druntime's declaration.
  LLType *const dtorTy =
      llvm::FunctionType::get(voidTy, {ptrTy}, /*isVarArg=*/false)
          ->getPointerTo();
  auto fnTy = llvm::FunctionType::get(
      voidTy, {ptrTy, sizeTy, sizeTy, dtorTy, ptrTy, sizeTy},
      /*isVarArg=*/false);
  return llvm::Function::Create(fnTy, llvm::GlobalValue::ExternalLinkage, name,
                                &gIR->module);
}

// Pushes a released unwind guard that destroys `count` values of `sd` and
// resets the value at index i from `init + i * initStride`, or zeros when
// `init` is null, and returns its slot.
llvm::Value *pushStructUnwindGuard(StructDeclaration *sd, uint64_t count,
                                   llvm::Constant *init, uint64_t initStride) {
  IRState &irs = *gIR;
  auto &funcGen = irs.funcGen();
  LLType *const ptrTy = getVoidPtrType();

  llvm::Constant *const dtor = DtoCallee(sd->dtor);

  // The slot holds the address of the guarded value while the guard is
  // armed, and null otherwise.
  llvm::AllocaInst *slot = DtoRawAlloca(ptrTy, 0, "unwindguard.slot");
  new llvm::StoreInst(getNullPtr(ptrTy), slot, funcGen.allocapoint);

  llvm::BasicBlock *beginBB = irs.insertBB("unwindguard");
  const auto savedInsertPoint = irs.saveInsertPoint();
  irs.ir->SetInsertPoint(beginBB);
  llvm::Function *const destroyFn = getUnwindDestroyFunction();
  LLType *const dtorTy = destroyFn->getFunctionType()->getParamType(3);
  irs.CreateCallOrInvoke(
      destroyFn, {DtoLoad(ptrTy, slot), DtoConstSize_t(count),
                  DtoConstSize_t(sd->type->size()), DtoBitCast(dtor, dtorTy),
                  DtoBitCast(init, ptrTy), DtoConstSize_t(initStride)});
  funcGen.scopes.pushUnwindOnlyCleanup(beginBB, irs.scopebb());
  return slot;
}

// The image a field guard resets `field` of `ad` from: null when the field's
// initial bytes are all zeros, else the field's bytes in the init symbol of
// `ad`, which hold the field's own initializer. Unlike the field type's init
// symbol, that one is linked anyway: a class's through its ClassInfo, and a
// struct's, usually, by the code that initializes a value before its
// constructor or postblit runs. A `= void` field is reset to zeros, LDC's
// image for a void initializer, i.e. its state before the constructor ran.
llvm::Constant *fieldInitImage(AggregateDeclaration *ad,
                               VarDeclaration *field, StructDeclaration *sd) {
  LLType *const ptrTy = getVoidPtrType();
  const bool fieldIsZeroInit = !field->_init && sd->zeroInit();
  StructDeclaration *const enclosingStruct = ad->isStructDeclaration();
  if (fieldIsZeroInit || (enclosingStruct && enclosingStruct->zeroInit()))
    return getNullPtr(ptrTy);
  DtoResolveDsymbol(ad);
  return llvm::ConstantExpr::getGetElementPtr(
      getI8Type(), DtoBitCast(getIrAggr(ad)->getInitSymbol(), ptrTy),
      DtoConstSize_t(field->offset), /*InBounds=*/true);
}

// Whether the front-end destructor of a temporary is `__gate || dtor`, which
// it builds for an argument before one that may throw an Exception; the gate
// is a compiler-generated bool temporary. The condition of a conditional gates
// the temporaries of its second arm the same way, but is const.
bool hasGatedDtor(VarDeclaration *vd) {
  auto le = vd->edtor ? vd->edtor->isLogicalExp() : nullptr;
  if (!le || le->op != EXP::orOr)
    return false;
  auto gateExp = le->e1->isVarExp();
  VarDeclaration *gate = gateExp ? gateExp->var->isVarDeclaration() : nullptr;
  return gate && (gate->storage_class & STCtemp) &&
         !(gate->storage_class & STCconst) && gate->type->ty == TY::Tbool;
}

// The address of the object that the current constructor or postblit builds.
LLValue *thisObject(AggregateDeclaration *ad) {
  LLValue *const thisArg = gIR->func()->thisArg;
  // A class reference is stored in a stack slot, a struct is passed by
  // reference.
  return ad->isClassDeclaration() ? DtoLoad(DtoType(ad->type), thisArg)
                                  : thisArg;
}

// Collects the parts of a comma expression, in evaluation order.
void collectCommaParts(Expression *e, std::vector<Expression *> &parts) {
  if (auto ce = e->isCommaExp()) {
    collectCommaParts(ce->e1, parts);
    collectCommaParts(ce->e2, parts);
  } else {
    parts.push_back(e);
  }
}

// Collects, in order, the calls of a generated destructor's body: the comma
// expression of destructor calls, preceded by the invariant call when
// invariants are on. The front end wraps them in compound and scope statements
// and may end the body with an empty return. Returns false when the body holds
// anything else.
bool collectDtorChainParts(Statement *s, std::vector<Expression *> &parts) {
  if (!s)
    return true;
  if (auto cs = s->isCompoundStatement()) {
    for (Statement *sub : *cs->statements) {
      if (!collectDtorChainParts(sub, parts))
        return false;
    }
    return true;
  }
  if (auto ss = s->isScopeStatement())
    return collectDtorChainParts(ss->statement, parts);
  if (auto rs = s->isReturnStatement())
    return rs->exp == nullptr;
  if (auto es = s->isExpStatement()) {
    if (!es->exp)
      return false;
    collectCommaParts(es->exp, parts);
    return true;
  }
  return false;
}

// Emits `parts` in order so that every part runs even when an earlier one
// raises: `try { a } finally { try { b } finally { c } }`.
void emitProtectedSequence(llvm::ArrayRef<Expression *> parts) {
  IRState &irs = *gIR;
  if (parts.size() == 1) {
    delete toElemDtor(parts.front());
    return;
  }

  auto &scopes = irs.funcGen().scopes;
  const CleanupCursor cleanupBefore = scopes.currentCleanupScope();
  {
    // The rest of the sequence is the cleanup of the first part.
    llvm::BasicBlock *restBB = irs.insertBB("dtorchain.rest");
    const auto savedInsertPoint = irs.saveInsertPoint();
    irs.ir->SetInsertPoint(restBB);
    emitProtectedSequence(parts.drop_front());
    scopes.pushCleanup(restBB, irs.scopebb());
  }

  delete toElemDtor(parts.front());

  llvm::BasicBlock *successBB = irs.insertBB("dtorchain.success");
  scopes.runCleanups(cleanupBefore, successBB);
  scopes.popCleanups(cleanupBefore);
  irs.ir->SetInsertPoint(successBB);
}

// Whether the field-wise postblit copies `field`, as `buildPostBlit` decides.
bool isCopiedByFieldPostblit(VarDeclaration *field) {
  if ((field->storage_class & STCref) || field->overlapped())
    return false;
  auto ts = field->type->baseElemOf()->isTypeStruct();
  return ts && ts->sym->postblit && field->type->size() > 0;
}

// Whether `e` is a field copy of a generated field-wise postblit: a call of a
// field's postblit or of `__ArrayPostblit`, as `buildPostBlit` emits them.
bool isFieldPostblitCopy(Expression *e) {
  auto ce = e->isCallExp();
  return ce && ce->f &&
         (ce->f->isPostBlitDeclaration() ||
          ce->f->ident == Id::__ArrayPostblit);
}

// References the marker `name` so that linking any object built from the
// module fails when no runtime built with -funwind-errors defines it.
void referenceUnwindErrorsMarker(const char *name) {
  const std::string irName = getIRMangledVarName(name, LINK::c);
  llvm::GlobalVariable *marker = gIR->module.getNamedGlobal(irName);
  if (!marker) {
    marker = declareGlobal(Loc(), gIR->module,
                           LLType::getInt8Ty(gIR->context()), irName,
                           /*isConstant=*/false, /*isThreadLocal=*/false,
                           /*useDLLImport=*/false);
  }
  auto ref = new llvm::GlobalVariable(
      gIR->module, getVoidPtrType(), /*isConstant=*/true,
      llvm::GlobalValue::InternalLinkage, marker, std::string(name) + ".ref");
  gIR->usedArray.push_back(ref);

  // On ELF, llvm.used only retains `ref` in the partition that holds
  // llvm.used itself, so a linker splitting full LTO into partitions can drop
  // `ref` under --gc-sections. A reference in a section flagged as retained
  // (SHF_GNU_RETAIN) keeps the check in every partition.
  const auto &triple = *global.params.targetTriple;
  if (triple.isOSBinFormatELF()) {
    const bool is64BitPointer =
        gIR->module.getDataLayout().getPointerSize() == 8;
    gIR->module.appendModuleInlineAsm(
        (llvm::Twine(".pushsection .data.rel.ro.") + name +
         ".retain,\"awR\",%progbits\n.p2align " +
         (is64BitPointer ? "3" : "2") + "\n" +
         (is64BitPointer ? ".quad " : ".long ") + name + "\n.popsection")
            .str());
  }
}

// Whether the module imports a module of the `std` or `etc.c` package, the
// packages Phobos ships; druntime ships the rest of `etc`.
bool importsPhobos(Module *m) {
  for (Module *imported : m->aimports) {
    // The outermost package of the imported module, and its child on the way
    // to the module (the module itself when it sits in the outermost one).
    Dsymbol *root = imported;
    Dsymbol *child = nullptr;
    while (root->parent) {
      child = root;
      root = root->parent;
    }
    const char *package = root->ident->toChars();
    if (strcmp(package, "std") == 0)
      return true;
    if (strcmp(package, "etc") == 0 && child != nullptr &&
        strcmp(child->ident->toChars(), "c") == 0)
      return true;
  }
  return false;
}

// The variable marked STCtemp that `exp` evaluates to, or null: a temporary the
// front end builds, or an element of a tuple variable or parameter.
VarDeclaration *temporaryOf(Expression *exp) {
  Expression *tail = exp;
  if (auto ce = tail->isCommaExp())
    tail = ce->getTail();
  auto ve = tail->isVarExp();
  VarDeclaration *vd = ve ? ve->var->isVarDeclaration() : nullptr;
  return vd && (vd->storage_class & STCtemp) ? vd : nullptr;
}

// The temporary that the constructor call `exp` builds, or null when `exp` is
// another expression. The front end builds a temporary in place, `(tmp = init,
// tmp).this(...)`; without the comma the call builds a variable, or a literal
// of a type without a destructor.
VarDeclaration *constructedTemporary(Expression *exp) {
  auto ce = exp->isCallExp();
  if (!ce || !ce->f || !ce->f->isCtorDeclaration())
    return nullptr;
  auto dve = ce->e1->isDotVarExp();
  return dve && dve->e1->isCommaExp() ? temporaryOf(dve->e1) : nullptr;
}

// Whether `exp` evaluates to storage made for its value alone: a call result, a
// literal, or a temporary the front end moves into the argument. Any other
// expression can name a variable the caller keeps, even as an rvalue: a
// conditional, a cast and an index use the storage of their operand.
bool hasOwnStorage(Expression *exp) {
  if (VarDeclaration *vd = temporaryOf(exp))
    return (vd->storage_class & STCrvalue) || hasGatedDtor(vd);
  Expression *tail = exp;
  if (auto ce = tail->isCommaExp())
    tail = ce->getTail();
  auto ce = tail->isCallExp();
  if (ce && ce->f && ce->f->isCtorDeclaration()) {
    // A constructor call evaluates to the object it builds.
    VarDeclaration *vd = constructedTemporary(ce);
    return vd && (vd->storage_class & STCnodtor);
  }
  return !tail->isLvalue() && (ce || tail->isStructLiteralExp() ||
                               tail->isArrayLiteralExp());
}

// Pushes and arms a guard for `val` and returns its slot, or null when its type
// needs none. The guard resets what it destroys, so it covers a bitwise copy
// unless `val` is in storage of its own.
llvm::Value *pushValueUnwindGuard(Type *type, DValue *val, bool ownsStorage) {
  llvm::Value *slot = pushUnwindGuard(type);
  if (slot) {
    armUnwindGuard(slot, ownsStorage && val->isLVal()
                             ? DtoLVal(val)
                             : DtoAllocaDump(val, ".unwindguard"));
  }
  return slot;
}

// The temporary a constructor call builds that `exp` is, or is a field of, or
// null. `alias this` converts such a call to a field of the temporary, unless a
// class reference leads to the field.
VarDeclaration *enclosingTemporary(Expression *exp) {
  Expression *object = exp;
  // The front end puts the temporaries of the constructor's arguments in front
  // of the call when a later argument may throw.
  if (auto ce = object->isCommaExp())
    object = ce->getTail();
  while (auto dve = object->isDotVarExp()) {
    if (!dve->e1->type->toBasetype()->isTypeStruct())
      break;
    object = dve->e1;
  }
  return constructedTemporary(object);
}

// Whether the value of `exp` is destroyed elsewhere on every path: it is a
// variable the caller keeps, or a temporary the front end destroys. A
// conditional's value is when the values of both arms are.
bool isDestroyedElsewhere(Expression *exp) {
  Expression *tail = exp;
  if (auto ce = tail->isCommaExp())
    tail = ce->getTail();
  if (auto ce = tail->isCondExp())
    return isDestroyedElsewhere(ce->e1) && isDestroyedElsewhere(ce->e2);
  VarDeclaration *const built = enclosingTemporary(exp);
  if (!built && !hasOwnStorage(exp) && exp->isLvalue())
    return true;
  // A gated temporary's own cleanup stops when the gate closes, before the
  // arguments are evaluated.
  VarDeclaration *vd = built ? built : temporaryOf(exp);
  return vd && vd->needsScopeDtor() && !hasGatedDtor(vd);
}
} // anonymous namespace

llvm::Value *pushUnwindGuard(Type *type) {
  uint64_t count = 0;
  StructDeclaration *sd = guardedStruct(type, count);
  if (!sd)
    return nullptr;

  // The struct must be resolved before its init symbol is taken.
  DtoResolveStruct(sd);
  llvm::Constant *const init =
      sd->zeroInit() ? static_cast<llvm::Constant *>(
                           getNullPtr(getVoidPtrType()))
                     : getIrAggr(sd)->getInitSymbol();
  return pushStructUnwindGuard(sd, count, init, /*initStride=*/0);
}

void armUnwindGuard(llvm::Value *slot, llvm::Value *addr) {
  DtoStore(DtoBitCast(addr, getVoidPtrType()), slot);
}

void releaseUnwindGuard(llvm::Value *slot) {
  DtoStore(getNullPtr(getVoidPtrType()), slot);
}

llvm::Value *pushTakenOverUnwindGuard(Expression *exp, DValue *val) {
  if (isDestroyedElsewhere(exp))
    return nullptr;
  const bool ownsStorage =
      enclosingTemporary(exp) != nullptr || hasOwnStorage(exp);
  return pushValueUnwindGuard(exp->type, val, ownsStorage);
}

llvm::Value *pushArgumentUnwindGuard(Parameter *formalParam,
                                     Expression *argexp, DValue *argval) {
  if (!formalParam || formalParam->isReference() ||
      (formalParam->storageClass & STClazy))
    return nullptr;
  if (!hasOwnStorage(argexp))
    return pushValueUnwindGuard(argexp->type, argval, /*ownsStorage=*/false);
  return pushTakenOverUnwindGuard(argexp, argval);
}

bool isUnwindDelegatingCtorCall(CallExp *e) {
  if (!unwindsErrors() || !e->f || !e->f->isCtorDeclaration())
    return false;
  FuncDeclaration *caller = gIR->func()->decl;
  if (!caller->isCtorDeclaration() || caller->isThis() != e->f->isThis())
    return false;
  auto dve = e->e1->isDotVarExp();
  return dve && dve->e1->op == EXP::this_;
}

void pushFieldUnwindGuards(FuncDeclaration *fd, TryFinallyStatement *scope) {
  if (!unwindsErrors() || scope != fd->unwindParamCleanup)
    return;
  PostBlitDeclaration *const postblit = fd->isPostBlitDeclaration();
  const bool isFieldPostblit =
      postblit && fd->isGenerated() && fd->ident == Id::__fieldPostblit;
  const bool isUserPostblit = postblit && !fd->isGenerated();
  if (!fd->isCtorDeclaration() && !isUserPostblit && !isFieldPostblit)
    return;
  // Like the stock constructor cleanup, -revert=dtorfields leaves a
  // constructor's fields alone.
  if (fd->isCtorDeclaration() &&
      global.params.dtorFields == FeatureState::disabled)
    return;
  AggregateDeclaration *ad = fd->isMemberDecl();
  if (!ad || !ad->fieldDtor || (ad->fieldDtor->storage_class & STCdisable))
    return;

  auto &state = gIR->funcGen().unwindFieldGuards;
  LLValue *const object = thisObject(ad);
  // Pushed in declaration order, so a landing pad runs them in reverse.
  for (VarDeclaration *field : ad->fields) {
    if ((field->storage_class & STCref) || field->overlapped())
      continue;
    const bool isCopied = isFieldPostblit && isCopiedByFieldPostblit(field);
    // __fieldPostblit guards only the fields it copies, the set the stock
    // scope(failure) handlers destroy.
    if (isFieldPostblit && !isCopied)
      continue;
    uint64_t count = 0;
    StructDeclaration *const sd = guardedStruct(field->type, count);
    llvm::Value *slot = nullptr;
    if (sd) {
      DtoResolveStruct(sd);
      // The initial values of a static array's elements lie one after another.
      slot = pushStructUnwindGuard(sd, count, fieldInitImage(ad, field, sd),
                                   /*initStride=*/sd->type->size());
    }
    const ptrdiff_t guardIndex =
        slot ? static_cast<ptrdiff_t>(state.fields.size()) : -1;
    if (isCopied)
      state.copiedFields.push_back(guardIndex);
    if (!slot)
      continue;
    LLValue *const addr = DtoLVal(DtoIndexAggregate(object, ad, field));
    state.fields.emplace_back(slot, addr);
    if (!isCopied)
      armUnwindGuard(slot, addr);
  }
  state.isFieldPostblit = isFieldPostblit && !state.fields.empty();
}

void armCopiedFieldUnwindGuard(Expression *e) {
  // Other statements, such as the invariant call, copy no field.
  if (!isFieldPostblitCopy(e))
    return;
  auto &state = gIR->funcGen().unwindFieldGuards;
  if (state.copiesEmitted >= state.copiedFields.size()) {
    error(gIR->func()->decl->loc,
          "internal error: `-funwind-errors` found more field copies than "
          "fields in `%s`",
          gIR->func()->decl->toPrettyChars());
    fatal();
  }
  const ptrdiff_t guardIndex = state.copiedFields[state.copiesEmitted++];
  if (guardIndex >= 0) {
    const auto &guard = state.fields[guardIndex];
    armUnwindGuard(guard.first, guard.second);
  }
}

void checkFieldUnwindGuards(FuncDeclaration *fd) {
  const auto &state = gIR->funcGen().unwindFieldGuards;
  if (state.isFieldPostblit &&
      state.copiesEmitted != state.copiedFields.size()) {
    error(fd->loc,
          "internal error: `-funwind-errors` expected %llu field copies in "
          "`%s`, found %llu",
          static_cast<unsigned long long>(state.copiedFields.size()),
          fd->toPrettyChars(),
          static_cast<unsigned long long>(state.copiesEmitted));
    fatal();
  }
}

void releaseFieldUnwindGuards() {
  for (const auto &guard : gIR->funcGen().unwindFieldGuards.fields)
    releaseUnwindGuard(guard.first);
}

void armFieldUnwindGuards() {
  for (const auto &guard : gIR->funcGen().unwindFieldGuards.fields)
    armUnwindGuard(guard.first, guard.second);
}

bool isReplacedByFieldUnwindGuards(TryCatchStatement *stmt) {
  const auto &state = gIR->funcGen().unwindFieldGuards;
  if (state.fields.empty())
    return false;
  for (Catch *c : *stmt->catches) {
    if (!c->isCtorFieldCleanup && !(state.isFieldPostblit && c->internalCatch))
      return false;
  }
  return true;
}

bool emitUnwindProtectedDtorChain(FuncDeclaration *fd) {
  // A disabled destructor has an empty body and is never called.
  if (!unwindsErrors() || !fd->isDtorDeclaration() || !fd->isGenerated() ||
      (fd->ident != Id::__fieldDtor && fd->ident != Id::__aggrDtor) ||
      (fd->storage_class & STCdisable))
    return false;

  std::vector<Expression *> parts;
  const bool allCalls =
      collectDtorChainParts(fd->fbody, parts) && !parts.empty() &&
      std::all_of(parts.begin(), parts.end(),
                  [](Expression *e) { return e->isCallExp(); });
  if (!allCalls) {
    error(fd->loc,
          "internal error: `-funwind-errors` found an unexpected body in `%s`",
          fd->toPrettyChars());
    fatal();
  }

  emitProtectedSequence(parts);
  return true;
}

void emitUnwindErrorsMarkers(Module *m) {
  if (!unwindsErrors())
    return;
  referenceUnwindErrorsMarker("_d_unwind_errors_druntime");
  // Not unconditional: druntime objects would then need Phobos, and druntime
  // links its own test runner without it.
  if (importsPhobos(m))
    referenceUnwindErrorsMarker("_d_unwind_errors_phobos");
}
