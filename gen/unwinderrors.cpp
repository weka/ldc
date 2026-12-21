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
#include "dmd/expression.h"
#include "gen/funcgenstate.h"
#include "gen/irstate.h"
#include "gen/llvmhelpers.h"
#include "gen/mangling.h"
#include "gen/tollvm.h"
#include "ir/iraggr.h"
#include "ir/irfunction.h"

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
  auto fnTy = llvm::FunctionType::get(
      LLType::getVoidTy(gIR->context()),
      {ptrTy, sizeTy, sizeTy, ptrTy, ptrTy, sizeTy}, /*isVarArg=*/false);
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
  irs.CreateCallOrInvoke(getUnwindDestroyFunction(),
                         {DtoLoad(ptrTy, slot), DtoConstSize_t(count),
                          DtoConstSize_t(sd->type->size()), dtor, init,
                          DtoConstSize_t(initStride)});
  funcGen.scopes.pushUnwindOnlyCleanup(beginBB, irs.scopebb());
  return slot;
}

// Whether the front-end destructor of a temporary is `__gate || dtor`, which
// it builds for an argument before one that may throw an Exception; the gate
// is a compiler-generated bool temporary.
bool hasGatedDtor(VarDeclaration *vd) {
  auto le = vd->edtor ? vd->edtor->isLogicalExp() : nullptr;
  if (!le || le->op != EXP::orOr)
    return false;
  auto gateExp = le->e1->isVarExp();
  VarDeclaration *gate = gateExp ? gateExp->var->isVarDeclaration() : nullptr;
  return gate && (gate->storage_class & STCtemp) &&
         gate->type->ty == TY::Tbool;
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
  Expression *tail = exp;
  if (auto ce = tail->isCommaExp())
    tail = ce->getTail();
  auto ve = tail->isVarExp();
  VarDeclaration *vd = ve ? ve->var->isVarDeclaration() : nullptr;
  if (vd && (vd->storage_class & STCtemp)) {
    // A gated temporary's own cleanup stops when the gate closes, before the
    // arguments are evaluated.
    if (vd->needsScopeDtor() && !hasGatedDtor(vd))
      return nullptr;
  } else if (exp->isLvalue()) {
    return nullptr;
  }
  llvm::Value *slot = pushUnwindGuard(exp->type);
  if (slot) {
    armUnwindGuard(slot, val->isLVal() ? DtoLVal(val)
                                       : DtoAllocaDump(val, ".unwindguard"));
  }
  return slot;
}

llvm::Value *pushArgumentUnwindGuard(Parameter *formalParam,
                                     Expression *argexp, DValue *argval) {
  if (!formalParam || formalParam->isReference() ||
      (formalParam->storageClass & STClazy))
    return nullptr;
  return pushTakenOverUnwindGuard(argexp, argval);
}
